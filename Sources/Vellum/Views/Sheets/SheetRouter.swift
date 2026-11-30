import SwiftUI
import PDFKit

struct SheetRouter: View {
    let sheet: SheetKind
    let editor: EditorState
    @ObservedObject var document: PDFFileDocument

    var body: some View {
        switch sheet {
        case .signature: SignatureSheet(editor: editor)
        case .textEdit(let request): TextEditSheet(editor: editor, request: request)
        case .link(let request): LinkSheet(editor: editor, request: request, pageCount: document.pdf.pageCount)
        case .security: SecuritySheet(editor: editor, current: document.security)
        case .export: ExportSheet(editor: editor)
        case .compress: CompressSheet(editor: editor)
        case .ocr: OCRSheet(editor: editor)
        case .compare: CompareSheet(editor: editor)
        case .preflight: PreflightSheet(items: PreflightService.run(document.pdf, security: document.security))
        case .split: SplitSheet(editor: editor, pageCount: document.pdf.pageCount)
        case .snapshots: SnapshotsSheet(editor: editor)
        }
    }
}

// MARK: - Signature

struct SignatureSheet: View {
    let editor: EditorState
    @Environment(\.dismiss) private var dismiss
    @State private var strokes: [[CGPoint]] = []
    @State private var current: [CGPoint] = []

    private let inkColor = Color(red: 0.10, green: 0.16, blue: 0.42)

    var body: some View {
        SheetScaffold(symbol: "signature", title: "Your Signature",
                      subtitle: "Draw with your trackpad or mouse. It’s stored only on this Mac.",
                      tint: .indigo, primaryTitle: "Save Signature",
                      primaryDisabled: strokes.isEmpty, primary: save) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
                    .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
                VStack {
                    Spacer()
                    HStack(alignment: .lastTextBaseline, spacing: 8) {
                        Text("×").font(.system(.title2, design: .serif)).foregroundStyle(.tertiary)
                        Rectangle().fill(.quaternary).frame(height: 1)
                    }
                    .padding(.horizontal, 28)
                    .padding(.bottom, 46)
                }
                if strokes.isEmpty && current.isEmpty {
                    Text("Sign here")
                        .font(.system(size: 30, design: .serif).italic())
                        .foregroundStyle(.tertiary)
                        .transition(.opacity)
                }
                Canvas { context, _ in
                    for stroke in strokes + [current] where stroke.count > 1 {
                        context.stroke(smooth(stroke), with: .color(inkColor),
                                       style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                    }
                }
            }
            .frame(height: 220)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { current.append($0.location) }
                    .onEnded { _ in
                        if current.count > 1 { strokes.append(current) }
                        current = []
                    }
            )
            .animation(Motion.gentle, value: strokes.isEmpty)

            HStack {
                Button("Clear") { withAnimation(Motion.spring) { strokes = []; current = [] } }
                    .disabled(strokes.isEmpty)
                Spacer()
                if editor.signatures.signature != nil {
                    Button("Remove Saved Signature", role: .destructive) {
                        editor.signatures.save(nil)
                        dismiss()
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .frame(width: 540)
    }

    private func smooth(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for i in 1..<points.count {
            let mid = CGPoint(x: (points[i - 1].x + points[i].x) / 2, y: (points[i - 1].y + points[i].y) / 2)
            path.addQuadCurve(to: mid, control: points[i - 1])
        }
        if let last = points.last { path.addLine(to: last) }
        return path
    }

    private func save() {
        let all = strokes.flatMap { $0 }
        guard let minX = all.map(\.x).min(), let maxX = all.map(\.x).max(),
              let minY = all.map(\.y).min(), let maxY = all.map(\.y).max() else { return }
        let w = max(maxX - minX, 1), h = max(maxY - minY, 1)
        let normalized = strokes.map { stroke in
            stroke.map { CGPoint(x: ($0.x - minX) / w, y: ($0.y - minY) / h) }
        }
        editor.signatures.save(Signature(strokes: normalized, aspect: w / h))
        editor.choose(.signature)
        editor.flash("Signature saved — drag on the page to place it", symbol: "signature")
        dismiss()
    }
}

// MARK: - Edit text

struct TextEditSheet: View {
    let editor: EditorState
    let request: TextEditRequest
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        SheetScaffold(symbol: "character.cursor.ibeam", title: "Edit Text",
                      subtitle: "The original line is covered and your text is set in a matching font.",
                      primaryTitle: "Replace", primaryDisabled: text == request.original, primary: {
            editor.commitTextEdit(request, newText: text)
            dismiss()
        }) {
            TextField("Text", text: $text, axis: .vertical)
                .font(.custom(request.fontName, size: min(max(request.fontSize, 12), 22)))
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...4)
            Text("Font: \(request.fontName), \(Int(request.fontSize)) pt")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: 480)
        .onAppear { text = request.original }
    }
}

// MARK: - Link

struct LinkSheet: View {
    let editor: EditorState
    let request: LinkRequest
    let pageCount: Int
    @Environment(\.dismiss) private var dismiss
    @State private var kind = 0
    @State private var address = "https://"
    @State private var page = 1

    var body: some View {
        SheetScaffold(symbol: "link", title: "Add Link", subtitle: "Point the selected area to a website or another page.",
                      tint: .blue, primaryTitle: "Add Link", primaryDisabled: !isValid, primary: {
            if kind == 0 {
                editor.commitLink(request, url: URL(string: address), pageNumber: nil)
            } else {
                editor.commitLink(request, url: nil, pageNumber: page)
            }
            dismiss()
        }) {
            Picker("Destination", selection: $kind) {
                Text("Website").tag(0)
                Text("Page in this document").tag(1)
            }
            .pickerStyle(.segmented)
            if kind == 0 {
                TextField("Address", text: $address).textFieldStyle(.roundedBorder)
            } else {
                Stepper("Page \(page) of \(pageCount)", value: $page, in: 1...max(pageCount, 1))
            }
        }
        .frame(width: 460)
    }

    private var isValid: Bool {
        kind == 1 || (URL(string: address)?.scheme != nil && address.count > 8)
    }
}

// MARK: - Security

struct SecuritySheet: View {
    let editor: EditorState
    @State var current: SecuritySettings
    @Environment(\.dismiss) private var dismiss
    @State private var confirm = ""

    var body: some View {
        SheetScaffold(symbol: "lock.doc", title: "Password & Permissions",
                      subtitle: "Encrypts the file with AES when you save. Keep the password somewhere safe.",
                      tint: .green, primaryTitle: "Apply", primaryDisabled: !passwordsMatch, primary: {
            editor.applySecurity(current)
            dismiss()
        }) {
            Form {
                Section("Opening the document") {
                    SecureField("Password to open", text: $current.userPassword)
                    SecureField("Confirm password", text: $confirm)
                    if !passwordsMatch {
                        Label("Passwords don’t match", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange).font(.caption)
                    }
                }
                Section("Permissions") {
                    Toggle("Allow printing", isOn: $current.allowPrinting)
                    Toggle("Allow copying text and images", isOn: $current.allowCopying)
                    Toggle("Allow editing, comments and form filling", isOn: $current.allowEditing)
                    SecureField("Owner password (to change permissions)", text: $current.ownerPassword)
                }
                if current.isProtected {
                    Button("Remove All Protection", role: .destructive) {
                        current = SecuritySettings()
                        confirm = ""
                    }
                }
            }
            .formStyle(.grouped)
            .frame(height: 340)
        }
        .frame(width: 500)
        .onAppear { confirm = current.userPassword }
    }

    private var passwordsMatch: Bool { current.userPassword == confirm }
}

// MARK: - Split

struct SplitSheet: View {
    let editor: EditorState
    let pageCount: Int
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0
    @State private var every = 2
    @State private var ranges = ""

    var body: some View {
        SheetScaffold(symbol: "scissors", title: "Split Document",
                      subtitle: "Save parts of this \(pageCount)-page document as separate PDFs.",
                      tint: .orange, primaryTitle: "Choose Folder…", primaryDisabled: mode == 2 && ranges.isEmpty, primary: {
            dismiss()
            switch mode {
            case 0: editor.split(.everyPage)
            case 1: editor.split(.every(every))
            default: editor.split(.ranges(ranges))
            }
        }) {
            Picker("Split", selection: $mode) {
                Text("Every page").tag(0)
                Text("Every N pages").tag(1)
                Text("Custom ranges").tag(2)
            }
            .pickerStyle(.radioGroup)
            if mode == 1 {
                Stepper("Every \(every) pages", value: $every, in: 1...max(pageCount, 1))
            } else if mode == 2 {
                TextField("e.g. 1-3, 4-10, 11", text: $ranges).textFieldStyle(.roundedBorder)
                Text("Each comma-separated range becomes its own file.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(width: 440)
    }
}

// MARK: - Snapshots

struct SnapshotsSheet: View {
    let editor: EditorState
    @Environment(\.dismiss) private var dismiss
    @State private var snapshots: [VersionSnapshot] = []
    @State private var name = ""

    var body: some View {
        SheetScaffold(symbol: "clock.arrow.circlepath", title: "Snapshots",
                      subtitle: "Named versions you can return to. The system’s File ▸ Revert To also keeps automatic versions.",
                      tint: .teal) {
            HStack {
                TextField("Snapshot name", text: $name).textFieldStyle(.roundedBorder)
                Button("Save Snapshot") {
                    editor.saveSnapshot(named: name.isEmpty ? "Snapshot" : name)
                    name = ""
                    reload()
                }
            }
            if snapshots.isEmpty {
                ContentUnavailableView("No Snapshots Yet", systemImage: "clock",
                                       description: Text("Save one before a big round of edits."))
                    .frame(height: 180)
            } else {
                List(snapshots) { snapshot in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(snapshot.name).font(.headline)
                            Text("\(snapshot.date.formatted(date: .abbreviated, time: .shortened)) · \(ByteCountFormatter.string(fromByteCount: Int64(snapshot.size), countStyle: .file))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Restore") {
                            editor.restoreSnapshot(snapshot)
                            dismiss()
                        }
                        Button {
                            SnapshotStore.delete(snapshot)
                            withAnimation { reload() }
                        } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                    }
                }
                .frame(height: 220)
            }
        }
        .frame(width: 520)
        .onAppear(perform: reload)
    }

    private func reload() { snapshots = SnapshotStore.list(for: editor.fileURL) }
}
