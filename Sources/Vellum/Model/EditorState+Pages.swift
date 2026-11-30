import SwiftUI
import PDFKit
import UniformTypeIdentifiers

enum SplitMode: Hashable {
    case everyPage
    case every(Int)
    case ranges(String)
}

extension EditorState {
    /// The selected pages in the sidebar, or the current page when nothing is selected.
    var targetPages: [Int] {
        let selected = selectedPages.filter { $0 < pageCount }.sorted()
        return selected.isEmpty ? [currentPageIndex] : selected
    }

    func insertBlankPage(after index: Int? = nil) {
        guard let pdf else { return }
        let insertAt = min((index ?? currentPageIndex) + 1, pdf.pageCount)
        let reference = pdf.page(at: max(0, insertAt - 1))?.bounds(for: .mediaBox).size ?? CGSize(width: 612, height: 792)
        let page = PDFPage()
        page.setBounds(CGRect(origin: .zero, size: reference), for: .mediaBox)
        perform("Insert Page") { doc in doc.insert(page, at: insertAt) }
        goToPage(insertAt)
    }

    func duplicatePages(_ indices: [Int]) {
        perform(indices.count == 1 ? "Duplicate Page" : "Duplicate Pages") { doc in
            for i in indices.sorted(by: >) {
                if let page = doc.page(at: i), let copy = page.copy() as? PDFPage {
                    doc.insert(copy, at: i + 1)
                }
            }
        }
    }

    func deletePages(_ indices: [Int]) {
        guard let pdf else { return }
        guard indices.count < pdf.pageCount else {
            flash("A document needs at least one page", symbol: "exclamationmark.triangle")
            return
        }
        perform(indices.count == 1 ? "Delete Page" : "Delete Pages") { doc in
            for i in indices.sorted(by: >) { doc.removePage(at: i) }
        }
        selectedPages = []
        flash(indices.count == 1 ? "Page deleted" : "\(indices.count) pages deleted", symbol: "trash")
    }

    func rotatePages(_ indices: [Int], by degrees: Int) {
        perform(degrees < 0 ? "Rotate Left" : "Rotate Right") { doc in
            for i in indices {
                guard let page = doc.page(at: i) else { continue }
                page.rotation = ((page.rotation + degrees) % 360 + 360) % 360
            }
        }
    }

    func movePages(from source: IndexSet, to destination: Int) {
        perform("Reorder Pages") { doc in
            let moving = source.compactMap { doc.page(at: $0) }
            for i in source.sorted(by: >) { doc.removePage(at: i) }
            let insertAt = destination - source.filter { $0 < destination }.count
            for (offset, page) in moving.enumerated() {
                doc.insert(page, at: insertAt + offset)
            }
        }
        selectedPages = []
    }

    func extractPages(_ indices: [Int]) {
        guard let pdf else { return }
        let out = PDFDocument()
        for i in indices.sorted() {
            if let copy = pdf.page(at: i)?.copy() as? PDFPage { out.insert(copy, at: out.pageCount) }
        }
        let base = fileURL?.deletingPathExtension().lastPathComponent ?? "Document"
        guard let url = Panels.save(name: "\(base) (pages \(PageRange.describe(indices))).pdf", types: [.pdf]) else { return }
        if out.write(to: url) {
            flash("Extracted \(indices.count) page(s)", symbol: "doc.on.doc")
        }
    }

    func insertPagesFromFile(at index: Int? = nil) {
        let urls = Panels.open(types: [.pdf, .image], multiple: true, message: "Choose PDFs or images to insert")
        insertPages(from: urls, at: index ?? currentPageIndex + 1)
    }

    func mergePDFs() {
        let urls = Panels.open(types: [.pdf], multiple: true, message: "Choose PDFs to append to this document")
        insertPages(from: urls, at: pageCount)
    }

    @discardableResult
    func insertPages(from urls: [URL], at index: Int) -> Bool {
        let pages = urls.flatMap { ConversionService.pages(from: $0) }
        guard !pages.isEmpty else { return false }
        let at = min(max(0, index), pageCount)
        perform(urls.count > 1 ? "Merge Documents" : "Insert Pages") { doc in
            for (offset, page) in pages.enumerated() { doc.insert(page, at: at + offset) }
        }
        flash("Added \(pages.count) page(s)", symbol: "plus.rectangle.on.rectangle")
        goToPage(at)
        return true
    }

    func split(_ mode: SplitMode) {
        guard let pdf else { return }
        let count = pdf.pageCount
        let groups: [[Int]]
        switch mode {
        case .everyPage:
            groups = (0..<count).map { [$0] }
        case .every(let n):
            let size = max(1, n)
            groups = stride(from: 0, to: count, by: size).map { Array($0..<min($0 + size, count)) }
        case .ranges(let text):
            groups = PageRange.groups(text, pageCount: count)
        }
        guard !groups.isEmpty else {
            flash("Those page ranges don’t match this document", symbol: "exclamationmark.triangle")
            return
        }
        guard let folder = Panels.chooseFolder(prompt: "Split Here") else { return }
        let base = fileURL?.deletingPathExtension().lastPathComponent ?? "Document"
        var written = 0
        for (n, group) in groups.enumerated() {
            let out = PDFDocument()
            for i in group {
                if let copy = pdf.page(at: i)?.copy() as? PDFPage { out.insert(copy, at: out.pageCount) }
            }
            let url = folder.appendingPathComponent("\(base) – part \(n + 1).pdf")
            if out.write(to: url) { written += 1 }
        }
        flash("Created \(written) file(s)", symbol: "scissors")
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    // MARK: Bookmarks (stored in the PDF outline so they travel with the file)

    func addBookmark(at index: Int? = nil, label: String? = nil) {
        guard let pdf else { return }
        let i = index ?? currentPageIndex
        guard let page = pdf.page(at: i) else { return }
        let snippet = (page.string ?? "")
            .split(whereSeparator: \.isNewline).first
            .map { String($0.prefix(48)).trimmingCharacters(in: .whitespaces) }
        let title = label ?? ((snippet?.isEmpty == false) ? "p.\(i + 1) — \(snippet!)" : "Page \(i + 1)")
        perform("Add Bookmark") { doc in
            let root: PDFOutline
            if let existing = doc.outlineRoot {
                root = existing
            } else {
                root = PDFOutline()
                doc.outlineRoot = root
            }
            let item = PDFOutline()
            item.label = title
            if let target = doc.page(at: i) {
                item.destination = PDFDestination(page: target, at: CGPoint(x: 0, y: target.bounds(for: .mediaBox).maxY))
            }
            root.insertChild(item, at: root.numberOfChildren)
        }
        flash("Bookmarked page \(i + 1)", symbol: "bookmark.fill")
    }

    func removeOutline(_ outline: PDFOutline) {
        perform("Remove Bookmark") { _ in outline.removeFromParent() }
    }

    func renameOutline(_ outline: PDFOutline, to label: String) {
        perform("Rename Bookmark") { _ in outline.label = label }
    }
}

enum PageRange {
    /// Parses "1-3, 5, 8-9" into zero-based page indices.
    static func parse(_ text: String, pageCount: Int) -> [Int] {
        var seen = Set<Int>()
        return groups(text, pageCount: pageCount).flatMap { $0 }.filter { seen.insert($0).inserted }
    }

    /// Each comma-separated item becomes one group.
    static func groups(_ text: String, pageCount: Int) -> [[Int]] {
        text.split(separator: ",").compactMap { part -> [Int]? in
            let bounds = part.split(separator: "-").map { Int($0.trimmingCharacters(in: .whitespaces)) }
            var indices: [Int] = []
            if bounds.count == 1, let a = bounds[0] {
                indices = [a - 1]
            } else if bounds.count == 2, let a = bounds[0], let b = bounds[1], a <= b {
                indices = Array((a - 1)...(b - 1))
            }
            let valid = indices.filter { $0 >= 0 && $0 < pageCount }
            return valid.isEmpty ? nil : valid
        }
    }

    static func describe(_ indices: [Int]) -> String {
        let sorted = indices.sorted()
        guard let first = sorted.first, let last = sorted.last else { return "" }
        return first == last ? "\(first + 1)" : "\(first + 1)-\(last + 1)"
    }
}
