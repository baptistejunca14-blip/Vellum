import SwiftUI
import PDFKit
import UniformTypeIdentifiers

// MARK: - Export

struct ExportSheet: View {
    let editor: EditorState
    @Environment(\.dismiss) private var dismiss
    @State private var format: ExportFormat = .docx
    @State private var range = 0
    @State private var custom = ""
    @State private var dpi: Double = 150
    @State private var quality: Double = 0.85
    @State private var includeImages = false

    var body: some View {
        SheetScaffold(symbol: "square.and.arrow.up.on.square", title: "Export",
                      subtitle: "Convert this PDF into another format.",
                      tint: .pink, primaryTitle: "Export…", primaryDisabled: pages.isEmpty, primary: {
            dismiss()
            editor.export(format, pages: pages, dpi: dpi, quality: quality, includeImages: includeImages)
        }) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(ExportFormat.allCases) { item in
                    FormatTile(format: item, isOn: item == format) {
                        withAnimation(Motion.spring) { format = item }
                    }
                }
            }
            Form {
                Picker("Pages", selection: $range) {
                    Text("All").tag(0)
                    Text("Current").tag(1)
                    Text("Selected in sidebar").tag(2)
                    Text("Custom").tag(3)
                }
                if range == 3 {
                    TextField("Range", text: $custom, prompt: Text("1-3, 7"))
                }
                if format.isImage {
                    LabeledContent("Resolution") {
                        Slider(value: $dpi, in: 72...600, step: 24) { Text("DPI") }
                        Text("\(Int(dpi)) dpi").monospacedDigit().frame(width: 60)
                    }
                }
                if format == .jpeg {
                    LabeledContent("Quality") {
                        Slider(value: $quality, in: 0.3...1)
                        Text("\(Int(quality * 100))%").monospacedDigit().frame(width: 60)
                    }
                }
                if format == .html {
                    Toggle("Include page images", isOn: $includeImages)
                }
            }
            .formStyle(.grouped)
            .frame(height: 170)
        }
        .frame(width: 580)
    }

    private var pages: [Int] {
        switch range {
        case 0: return Array(0..<editor.pageCount)
        case 1: return [editor.currentPageIndex]
        case 2: return editor.targetPages
        default: return PageRange.parse(custom, pageCount: editor.pageCount)
        }
    }
}

private struct FormatTile: View {
    let format: ExportFormat
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: format.symbol)
                    .font(.system(size: 20))
                    .symbolEffect(.bounce, value: isOn)
                Text(format.title).font(.caption.weight(.medium)).multilineTextAlignment(.center)
                Text(format.detail).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2)
            }
            .frame(maxWidth: .infinity, minHeight: 92)
            .padding(6)
            .background(isOn ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isOn ? Color.accentColor : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverLift(1.03)
    }
}

// MARK: - Compress

struct CompressSheet: View {
    let editor: EditorState
    @State private var level: CompressionLevel = .balanced
    @State private var flatten = false
    @State private var result: (Int, Int)?

    var body: some View {
        SheetScaffold(symbol: "arrow.down.right.and.arrow.up.left", title: "Compress",
                      subtitle: "Saves a smaller copy. Your original stays untouched.",
                      tint: .mint, primaryTitle: "Save Copy…", primary: {
            withAnimation(Motion.spring) { result = editor.compress(level, flattenAnnotations: flatten) }
        }) {
            Picker("Level", selection: $level) {
                ForEach(CompressionLevel.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(level.detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .id(level)
                .transition(.opacity)
                .animation(Motion.gentle, value: level)
            Toggle("Flatten annotations and form fields", isOn: $flatten)
            if let result {
                let before = result.0
                let after = result.1
                let saved = before > 0 ? 100 - Int(Double(after) / Double(before) * 100) : 0
                HStack(spacing: 14) {
                    SizeBar(label: "Before", bytes: before, fraction: 1, tint: .secondary)
                    SizeBar(label: "After", bytes: after, fraction: before > 0 ? Double(after) / Double(before) : 1, tint: .mint)
                    Text(saved > 0 ? "−\(saved)%" : "No gain")
                        .font(Typography.display(26))
                        .foregroundStyle(saved > 0 ? Color.mint : Color.secondary)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: 480)
    }
}

private struct SizeBar: View {
    let label: String
    let bytes: Int
    let fraction: Double
    let tint: Color
    @State private var grown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            GeometryReader { geo in
                Capsule().fill(.quaternary)
                    .overlay(alignment: .leading) {
                        Capsule().fill(tint.gradient).frame(width: geo.size.width * (grown ? min(fraction, 1) : 0))
                    }
            }
            .frame(height: 8)
            Text(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                .font(.caption.monospacedDigit())
        }
        .onAppear { withAnimation(Motion.bouncy.delay(0.1)) { grown = true } }
    }
}

// MARK: - OCR

struct OCRSheet: View {
    let editor: EditorState
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.ocrAccurate) private var accurate = true
    @State private var allPages = true
    @State private var skipText = true
    @State private var progress: Double?
    @State private var done: Int?
    @State private var failed = 0

    var body: some View {
        SheetScaffold(symbol: "text.viewfinder", title: "Recognise Text",
                      subtitle: "Turns scanned pages into searchable, selectable text. Runs entirely on this Mac.",
                      tint: .purple, primaryTitle: done == nil ? "Recognise" : "Close",
                      primaryDisabled: progress != nil && done == nil, primary: {
            if done != nil { dismiss(); return }
            run()
        }) {
            Form {
                Picker("Pages", selection: $allPages) {
                    Text("Whole document").tag(true)
                    Text("Current page").tag(false)
                }
                Toggle("Skip pages that already have text", isOn: $skipText)
                Picker("Recognition", selection: $accurate) {
                    Text("Accurate").tag(true)
                    Text("Fast").tag(false)
                }
                .pickerStyle(.segmented)
            }
            .formStyle(.grouped)
            .frame(height: 150)
            .disabled(progress != nil)

            if let progress {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: progress)
                        .tint(.purple)
                        .animation(Motion.gentle, value: progress)
                    if let done {
                        Label(ocrSummary(done: done, failed: failed),
                              systemImage: failed > 0 && done == 0 ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(failed > 0 && done == 0 ? Color.orange : Color.green)
                            .transition(.scale.combined(with: .opacity))
                    } else {
                        Text("Reading pages…").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(width: 480)
    }

    private func ocrSummary(done: Int, failed: Int) -> String {
        var parts: [String] = []
        if done > 0 { parts.append("Made \(done) page(s) searchable.") }
        if failed > 0 { parts.append("Couldn’t read \(failed) page(s).") }
        if parts.isEmpty { parts.append("No pages needed recognition.") }
        return parts.joined(separator: " ")
    }

    private func run() {
        let pages = allPages ? Array(0..<editor.pageCount) : [editor.currentPageIndex]
        progress = 0
        Task { @MainActor in
            let result = await editor.runOCR(pages: pages, accurate: accurate, skipPagesWithText: skipText) { value in
                Task { @MainActor in progress = value }
            }
            withAnimation(Motion.bouncy) {
                progress = 1
                failed = result.failed
                done = result.done
            }
        }
    }
}

// MARK: - Compare

struct CompareSheet: View {
    let editor: EditorState
    @State private var diffs: [PageDiff] = []
    @State private var otherName: String?
    @State private var selected: Int?
    @State private var onlyChanged = true

    var body: some View {
        SheetScaffold(symbol: "arrow.left.arrow.right", title: "Compare Documents",
                      subtitle: otherName.map { "This document → \($0)" } ?? "Pick a revised version to see what changed, word by word.",
                      tint: .cyan, primaryTitle: "Choose PDF…", primary: choose) {
            if diffs.isEmpty {
                ContentUnavailableView("Nothing Compared Yet", systemImage: "doc.on.doc",
                                       description: Text("Removed words appear struck through in red; added words in green."))
                    .frame(height: 320)
            } else {
                let visible = diffs.filter { !onlyChanged || $0.changes > 0 }
                HStack(alignment: .top, spacing: 0) {
                    List(visible, selection: $selected) { diff in
                        HStack {
                            Text("Page \(diff.id + 1)")
                            Spacer()
                            Text(diff.changes == 0 ? "—" : "\(diff.changes)")
                                .font(.caption.monospacedDigit())
                                .padding(.horizontal, 6)
                                .background(diff.changes == 0 ? Color.clear : Color.orange.opacity(0.2), in: Capsule())
                        }
                        .tag(diff.id)
                    }
                    .frame(width: 160)
                    Divider()
                    ScrollView {
                        if let id = selected ?? visible.first?.id, let diff = diffs.first(where: { $0.id == id }) {
                            Text(rendered(diff))
                                .font(.system(.body, design: .serif))
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                                .id(id)
                                .transition(.opacity)
                        }
                    }
                    .animation(Motion.gentle, value: selected)
                }
                .frame(height: 340)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                Toggle("Show only pages with changes", isOn: $onlyChanged)
            }
        }
        .frame(width: 720)
    }

    private func choose() {
        guard let pdf = editor.pdf,
              let url = Panels.open(types: [.pdf], multiple: false, message: "Choose the revised document").first,
              let other = PDFDocument(url: url) else { return }
        otherName = url.lastPathComponent
        withAnimation(Motion.spring) {
            diffs = CompareService.compare(pdf, other)
            selected = diffs.first { $0.changes > 0 }?.id
        }
    }

    private func rendered(_ diff: PageDiff) -> AttributedString {
        var out = AttributedString()
        for token in diff.tokens {
            var piece = AttributedString(token.text)
            switch token.kind {
            case .same:
                break
            case .added:
                piece.swiftUI.foregroundColor = .green
                piece.swiftUI.backgroundColor = Color.green.opacity(0.12)
            case .removed:
                piece.swiftUI.foregroundColor = .red
                piece.swiftUI.strikethroughStyle = .single
                piece.swiftUI.backgroundColor = Color.red.opacity(0.10)
            }
            out.append(piece)
            if !token.text.hasSuffix(" ") { out.append(AttributedString(" ")) }
        }
        return out
    }
}

// MARK: - Preflight

struct PreflightSheet: View {
    let items: [PreflightItem]
    @State private var revealed = 0

    var body: some View {
        SheetScaffold(symbol: "checklist", title: "Preflight",
                      subtitle: "Checks for print, archiving (PDF/A, PDF/X) and accessibility.", tint: .orange) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: icon(item.status))
                                .font(.title3)
                                .foregroundStyle(color(item.status))
                                .symbolEffect(.bounce, value: revealed > index)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.headline)
                                Text(item.detail).font(.callout).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .opacity(revealed > index ? 1 : 0)
                        .offset(y: revealed > index ? 0 : 8)
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(height: 360)
        }
        .frame(width: 520)
        .task {
            for i in 1...max(items.count, 1) {
                try? await Task.sleep(for: .milliseconds(70))
                withAnimation(Motion.spring) { revealed = i }
            }
        }
    }

    private func icon(_ status: PreflightItem.Status) -> String {
        switch status {
        case .pass: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    private func color(_ status: PreflightItem.Status) -> Color {
        switch status {
        case .pass: return .green
        case .warning: return .orange
        case .info: return .blue
        }
    }
}
