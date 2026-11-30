import SwiftUI
import PDFKit

struct InspectorView: View {
    @Bindable var editor: EditorState
    @ObservedObject var document: PDFFileDocument

    var body: some View {
        VStack(spacing: 0) {
            Picker("Inspector", selection: $editor.inspectorTab) {
                ForEach(InspectorTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)

            Divider()

            Group {
                switch editor.inspectorTab {
                case .style: StyleInspector(editor: editor)
                case .info: DocumentInspector(editor: editor, document: document)
                case .assistant: AIPanel(editor: editor)
                }
            }
            .transition(.opacity)
            .animation(Motion.gentle, value: editor.inspectorTab)
        }
    }
}

// MARK: - Style

private struct StyleInspector: View {
    @Bindable var editor: EditorState

    var body: some View {
        Form {
            Section("Tool") {
                HStack(spacing: 12) {
                    Image(systemName: editor.tool.symbol)
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 40, height: 40)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .symbolEffect(.bounce, value: editor.tool)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(editor.tool.title).font(.headline)
                        Text(editor.tool.hint).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .id(editor.tool)
                .transition(.push(from: .trailing))
                .animation(Motion.spring, value: editor.tool)
            }

            Section("Ink") {
                ColorSwatches(selected: editor.ink) { editor.ink = $0 }
                if editor.tool.usesStroke {
                    LabeledContent("Stroke") {
                        Slider(value: $editor.lineWidth, in: 0.5...12)
                    }
                }
                if editor.tool.usesFont {
                    Stepper("Font size  \(Int(editor.fontSize)) pt", value: $editor.fontSize, in: 6...96)
                }
                if editor.tool == .rectangle || editor.tool == .oval {
                    Toggle("Fill shapes", isOn: $editor.fillShapes)
                }
                if editor.tool == .stamp {
                    Picker("Stamp", selection: $editor.stamp) {
                        ForEach(StampKind.allCases) { kind in
                            Text(kind.label).foregroundStyle(Color(nsColor: kind.nsColor)).tag(kind)
                        }
                    }
                }
            }

            if editor.tool == .signature {
                Section("Signature") {
                    if let signature = editor.signatures.signature {
                        SignaturePreview(signature: signature)
                            .frame(height: 70)
                    } else {
                        Text("No signature saved yet.").foregroundStyle(.secondary)
                    }
                    Button("Draw New Signature…") { editor.activeSheet = .signature }
                }
            }

            if editor.tool == .redact || editor.pendingRedactionCount > 0 {
                Section("Redaction") {
                    LabeledContent("Marked areas", value: "\(editor.pendingRedactionCount)")
                    Text("Applying permanently removes everything under the marks by flattening those pages.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Apply Redactions", role: .destructive) { editor.applyRedactions() }
                        .disabled(editor.pendingRedactionCount == 0)
                }
            }

            if let annotation = editor.selectedAnnotation {
                SelectionSection(annotation: annotation, editor: editor)
                    .id(ObjectIdentifier(annotation))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .formStyle(.grouped)
        .animation(Motion.spring, value: editor.selectedAnnotation)
    }
}

private struct SelectionSection: View {
    let annotation: PDFAnnotation
    let editor: EditorState
    @State private var text = ""

    var body: some View {
        Section {
            LabeledContent("Type") {
                Label(AnnotationInfo.title(for: annotation), systemImage: AnnotationInfo.symbol(for: annotation))
            }
            if let author = annotation.userName { LabeledContent("Author", value: author) }
            if let date = annotation.modificationDate {
                LabeledContent("Modified", value: date.formatted(date: .abbreviated, time: .shortened))
            }
            if !EditorState.isRedaction(annotation) {
                TextField("Comment or text", text: $text, axis: .vertical)
                    .lineLimit(3...8)
                ColorSwatches(selected: nil) { editor.recolor(annotation, with: $0) }
            }
            HStack {
                Button("Apply Text") {
                    editor.updateAnnotation(annotation, name: "Edit Annotation") { $0.contents = text }
                }
                .disabled(text == (annotation.contents ?? ""))
                Spacer()
                Button(role: .destructive) { editor.delete(annotation) } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        } header: {
            Text("Selection")
        }
        .onAppear { text = annotation.contents ?? "" }
    }
}

struct SignaturePreview: View {
    let signature: Signature

    var body: some View {
        Canvas { context, size in
            let aspect = max(signature.aspect, 0.1)
            var w = size.width, h = size.width / aspect
            if h > size.height { h = size.height; w = h * aspect }
            let origin = CGPoint(x: (size.width - w) / 2, y: (size.height - h) / 2)
            for stroke in signature.strokes where stroke.count > 1 {
                var path = Path()
                path.addLines(stroke.map { CGPoint(x: origin.x + $0.x * w, y: origin.y + $0.y * h) })
                context.stroke(path, with: .color(Color(red: 0.1, green: 0.16, blue: 0.42)),
                               style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

// MARK: - Document

private struct DocumentInspector: View {
    let editor: EditorState
    @ObservedObject var document: PDFFileDocument
    @State private var title = ""
    @State private var author = ""
    @State private var subject = ""
    @State private var keywords = ""

    var body: some View {
        let pdf = document.pdf
        let attributes = pdf.documentAttributes ?? [:]
        Form {
            Section("Properties") {
                TextField("Title", text: $title)
                TextField("Author", text: $author)
                TextField("Subject", text: $subject)
                TextField("Keywords", text: $keywords, prompt: Text("comma, separated"))
                Button("Save Properties") {
                    editor.updateMetadata(title: title, author: author, subject: subject, keywords: keywords)
                }
            }

            Section("Document") {
                LabeledContent("Pages", value: "\(pdf.pageCount)")
                LabeledContent("PDF version", value: "\(pdf.majorVersion).\(pdf.minorVersion)")
                if let size = pdf.dataRepresentation()?.count {
                    LabeledContent("Size", value: ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                }
                if let created = attributes[PDFDocumentAttribute.creationDateAttribute] as? Date {
                    LabeledContent("Created", value: created.formatted(date: .abbreviated, time: .shortened))
                }
                if let producer = attributes[PDFDocumentAttribute.producerAttribute] as? String {
                    LabeledContent("Producer", value: producer)
                }
            }

            Section("Security") {
                let protected = document.security.isProtected || pdf.isEncrypted
                Label(protected ? "Protected" : "Not protected", systemImage: protected ? "lock.fill" : "lock.open")
                    .foregroundStyle(protected ? Color.green : Color.secondary)
                Button("Password & Permissions…") { editor.activeSheet = .security }
            }

            if let url = editor.fileURL {
                Section("Location") {
                    Text(url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    HStack {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        ShareLink(item: url)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: load)
        .onChange(of: document.revision) { _, _ in load() }
    }

    private func load() {
        let attributes = document.pdf.documentAttributes ?? [:]
        title = attributes[PDFDocumentAttribute.titleAttribute] as? String ?? ""
        author = attributes[PDFDocumentAttribute.authorAttribute] as? String ?? ""
        subject = attributes[PDFDocumentAttribute.subjectAttribute] as? String ?? ""
        if let list = attributes[PDFDocumentAttribute.keywordsAttribute] as? [String] {
            keywords = list.joined(separator: ", ")
        } else {
            keywords = attributes[PDFDocumentAttribute.keywordsAttribute] as? String ?? ""
        }
    }
}
