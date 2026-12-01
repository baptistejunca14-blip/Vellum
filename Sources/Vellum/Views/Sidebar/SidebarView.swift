import SwiftUI
import PDFKit

struct SidebarView: View {
    @Bindable var editor: EditorState
    @ObservedObject var document: PDFFileDocument

    var body: some View {
        VStack(spacing: 0) {
            Picker("Sidebar", selection: $editor.sidebarMode) {
                ForEach(SidebarMode.allCases) { mode in
                    Image(systemName: mode.symbol).help(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            // Switching tabs must not animate: fading a `List` in or out while it is being
            // laid out makes NSTableView throw on macOS 14 (automatic row heights), which
            // crashed the app. `.id` gives each tab a fresh view, and the transaction
            // keeps the swap instantaneous.
            Group {
                switch editor.sidebarMode {
                case .thumbnails: ThumbnailList(editor: editor, document: document)
                case .outline: OutlineList(editor: editor, document: document)
                case .annotations: AnnotationList(editor: editor, document: document)
                case .search: SearchResultsList(editor: editor)
                }
            }
            .id(editor.sidebarMode)
            .transaction { $0.animation = nil }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Pages

private struct ThumbnailList: View {
    @Bindable var editor: EditorState
    @ObservedObject var document: PDFFileDocument

    var body: some View {
        let count = document.pdf.pageCount
        let revision = document.revision
        ScrollViewReader { proxy in
            List(selection: $editor.selectedPages) {
                ForEach(0..<count, id: \.self) { index in
                    ThumbnailCell(page: document.pdf.page(at: index), index: index,
                                  isCurrent: index == editor.currentPageIndex, revision: revision)
                        .tag(index)
                        .id(index)
                        .contextMenu { menu(for: index) }
                }
                .onMove { source, destination in editor.movePages(from: source, to: destination) }
            }
            .listStyle(.sidebar)
            .onChange(of: editor.selectedPages) { _, selection in
                if selection.count == 1, let index = selection.first, index != editor.currentPageIndex {
                    editor.goToPage(index)
                }
            }
            .onChange(of: editor.currentPageIndex) { _, index in
                withAnimation(Motion.gentle) { proxy.scrollTo(index, anchor: .center) }
            }
        }
    }

    private func pages(for index: Int) -> [Int] {
        editor.selectedPages.contains(index) ? editor.selectedPages.sorted() : [index]
    }

    @ViewBuilder
    private func menu(for index: Int) -> some View {
        Button("Insert Blank Page After") { editor.insertBlankPage(after: index) }
        Button("Insert Pages from File…") { editor.insertPagesFromFile(at: index + 1) }
        Button("Duplicate") { editor.duplicatePages(pages(for: index)) }
        Divider()
        Button("Rotate Left") { editor.rotatePages(pages(for: index), by: -90) }
        Button("Rotate Right") { editor.rotatePages(pages(for: index), by: 90) }
        Divider()
        Button("Add Bookmark") { editor.addBookmark(at: index) }
        Button("Extract…") { editor.extractPages(pages(for: index)) }
        Divider()
        Button("Delete", role: .destructive) { editor.deletePages(pages(for: index)) }
    }
}

private struct ThumbnailCell: View {
    let page: PDFPage?
    let index: Int
    let isCurrent: Bool
    let revision: Int
    @State private var image: NSImage?

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .transition(.opacity)
                } else {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.quaternary)
                        .aspectRatio(0.77, contentMode: .fit)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .shadow(color: .black.opacity(isCurrent ? 0.25 : 0.14), radius: isCurrent ? 7 : 3, y: 2)
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: isCurrent ? 2.5 : 0)
                    .padding(-4)
            )
            .frame(maxWidth: 130, maxHeight: 170)
            .scaleEffect(isCurrent ? 1 : 0.95)

            Text("\(index + 1)")
                .font(.caption.monospacedDigit().weight(.medium))
                .padding(.horizontal, 7)
                .padding(.vertical, 1)
                .foregroundStyle(isCurrent ? AnyShapeStyle(Color.white) : AnyShapeStyle(.secondary))
                .background(isCurrent ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.clear), in: Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .animation(Motion.spring, value: isCurrent)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(index + 1)")
        .task(id: "\(revision)-\(index)") {
            let thumb = page?.thumbnail(of: NSSize(width: 260, height: 340), for: .cropBox)
            withAnimation(Motion.gentle) { image = thumb }
        }
    }
}

// MARK: - Bookmarks

private struct OutlineNode: Identifiable {
    let id: ObjectIdentifier
    let outline: PDFOutline
    let label: String
    let pageIndex: Int?
    let children: [OutlineNode]?
}

private struct OutlineList: View {
    let editor: EditorState
    @ObservedObject var document: PDFFileDocument
    @State private var renaming: PDFOutline?
    @State private var newName = ""

    var body: some View {
        let _ = document.revision
        let nodes = build(document.pdf.outlineRoot)
        VStack(spacing: 0) {
            if nodes.isEmpty {
                ContentUnavailableView("No Bookmarks", systemImage: "bookmark",
                                       description: Text("Press ⌘D to bookmark the current page."))
                    .frame(maxHeight: .infinity)
            } else {
                List(nodes, children: \.children) { node in
                    Button {
                        if let i = node.pageIndex { editor.goToPage(i) }
                    } label: {
                        HStack {
                            Label(node.label, systemImage: node.children == nil ? "bookmark" : "book.closed")
                                .lineLimit(1)
                            Spacer()
                            if let i = node.pageIndex {
                                Text("\(i + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Rename…") { newName = node.label; renaming = node.outline }
                        Button("Delete", role: .destructive) { editor.removeOutline(node.outline) }
                    }
                }
                .listStyle(.sidebar)
            }
            Divider()
            Button { editor.addBookmark() } label: {
                Label("Bookmark This Page", systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderless)
            .padding(10)
        }
        .alert("Rename Bookmark", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") { if let r = renaming { editor.renameOutline(r, to: newName) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func build(_ parent: PDFOutline?) -> [OutlineNode] {
        guard let parent else { return [] }
        return (0..<parent.numberOfChildren).compactMap { i in
            guard let child = parent.child(at: i) else { return nil }
            let kids = build(child)
            let index = child.destination?.page.map { document.pdf.index(for: $0) }
            return OutlineNode(id: ObjectIdentifier(child), outline: child, label: child.label ?? "Untitled",
                               pageIndex: index, children: kids.isEmpty ? nil : kids)
        }
    }
}

// MARK: - Annotations

enum AnnotationInfo {
    static func title(for annotation: PDFAnnotation) -> String {
        switch (annotation.type ?? "").lowercased() {
        case "highlight": return "Highlight"
        case "underline": return "Underline"
        case "strikeout": return "Strikethrough"
        case "text": return "Note"
        case "freetext": return "Text"
        case "ink": return annotation.contents?.hasPrefix("Signed by") == true ? "Signature" : "Drawing"
        case "square": return EditorState.isRedaction(annotation) ? "Redaction" : "Rectangle"
        case "circle": return "Oval"
        case "line": return "Line"
        case "stamp": return "Stamp"
        case "link": return "Link"
        case "widget": return "Form Field"
        default: return annotation.type ?? "Annotation"
        }
    }

    static func symbol(for annotation: PDFAnnotation) -> String {
        switch (annotation.type ?? "").lowercased() {
        case "highlight": return "highlighter"
        case "underline": return "underline"
        case "strikeout": return "strikethrough"
        case "text": return "note.text"
        case "freetext": return "textformat"
        case "ink": return annotation.contents?.hasPrefix("Signed by") == true ? "signature" : "scribble.variable"
        case "square": return EditorState.isRedaction(annotation) ? "eye.slash" : "rectangle"
        case "circle": return "circle"
        case "line": return "line.diagonal"
        case "link": return "link"
        case "widget": return "character.textbox"
        default: return "seal"
        }
    }
}

private struct AnnotationList: View {
    let editor: EditorState
    @ObservedObject var document: PDFFileDocument

    var body: some View {
        let _ = document.revision
        let pdf = document.pdf
        let groups: [(Int, [PDFAnnotation])] = (0..<pdf.pageCount).compactMap { i in
            let items = (pdf.page(at: i)?.annotations ?? []).filter { ($0.type ?? "").lowercased() != "popup" }
            return items.isEmpty ? nil : (i, items)
        }
        if groups.isEmpty {
            ContentUnavailableView("No Annotations", systemImage: "text.bubble",
                                   description: Text("Highlights, notes, drawings and form fields appear here."))
        } else {
            List {
                ForEach(groups, id: \.0) { index, items in
                    Section("Page \(index + 1)") {
                        ForEach(items, id: \.self) { annotation in
                            AnnotationRow(annotation: annotation, isSelected: editor.selectedAnnotation === annotation)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    editor.goToPage(index)
                                    editor.select(annotation)
                                    editor.inspectorShown = true
                                    editor.inspectorTab = .style
                                }
                                .contextMenu {
                                    Button("Delete", role: .destructive) { editor.delete(annotation) }
                                }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }
}

private struct AnnotationRow: View {
    let annotation: PDFAnnotation
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: AnnotationInfo.symbol(for: annotation))
                .foregroundStyle(Color(nsColor: annotation.color.withAlphaComponent(1)))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(AnnotationInfo.title(for: annotation)).font(.callout.weight(.medium))
                if let text = annotation.contents, !text.isEmpty, !EditorState.isRedaction(annotation) {
                    Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if let author = annotation.userName {
                    Text(author).font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .background(isSelected ? Color.accentColor.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Search results

private struct SearchResultsList: View {
    let editor: EditorState

    var body: some View {
        if editor.searchResults.isEmpty {
            ContentUnavailableView.search(text: editor.searchText)
        } else {
            VStack(spacing: 0) {
                Text("\(editor.searchResults.count) match\(editor.searchResults.count == 1 ? "" : "es")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 4)
                List {
                    ForEach(Array(editor.searchResults.enumerated()), id: \.offset) { offset, selection in
                        SearchRow(selection: selection, query: editor.searchText, isCurrent: offset == editor.searchIndex)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                editor.searchIndex = offset
                                editor.reveal(selection)
                            }
                    }
                }
                .listStyle(.sidebar)
            }
        }
    }
}

private struct SearchRow: View {
    let selection: PDFSelection
    let query: String
    let isCurrent: Bool

    var body: some View {
        let page = selection.pages.first
        let pageNumber = page.flatMap { $0.document?.index(for: $0) }.map { $0 + 1 } ?? 0
        HStack(alignment: .top, spacing: 8) {
            Text("\(pageNumber)")
                .font(.caption2.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white)
                .frame(minWidth: 22)
                .padding(.vertical, 2)
                .background(isCurrent ? Color.accentColor : Color.secondary.opacity(0.6), in: Capsule())
            Text(snippet)
                .font(.caption)
                .lineLimit(3)
        }
        .padding(.vertical, 2)
    }

    private var snippet: AttributedString {
        guard let extended = selection.copy() as? PDFSelection else { return AttributedString(selection.string ?? "") }
        extended.extend(atStart: 36)
        extended.extend(atEnd: 36)
        let raw = (extended.string ?? "").replacingOccurrences(of: "\n", with: " ")
        var text = AttributedString(raw)
        if let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
            text[range].inlinePresentationIntent = .stronglyEmphasized
            text[range].swiftUI.backgroundColor = InkColor.palette[0].color.opacity(0.45)
        }
        return text
    }
}
