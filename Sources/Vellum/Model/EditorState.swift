import SwiftUI
import AppKit
import PDFKit
import Observation

/// Per-window editing state: the active tool, view settings, selection, search and assistant.
@Observable
final class EditorState {
    // Tools
    var tool: Tool = .select
    var ink: InkColor = InkColor.palette[0]
    var lineWidth: CGFloat = 2
    var fontSize: CGFloat = 14
    var fillShapes = false
    var stamp: StampKind = .approved

    // View
    var displayMode: PDFDisplayMode = .singlePageContinuous
    var displaysAsBook = false
    var currentPageIndex = 0
    var scale: CGFloat = 1
    var sidebarMode: SidebarMode = .thumbnails
    var inspectorShown = true
    var inspectorTab: InspectorTab = .style

    // Search
    var searchText = ""
    var searchResults: [PDFSelection] = []
    var searchIndex = 0

    // Selection and presentation
    var selectedAnnotation: PDFAnnotation?
    var selectedPages: Set<Int> = []
    var activeSheet: SheetKind?
    var toast: Toast?

    // Assistant
    var chat: [ChatMessage] = []
    var aiBusy = false

    let signatures = SignatureStore()

    @ObservationIgnored weak var pdfView: EditorPDFView?
    @ObservationIgnored private(set) var document: PDFFileDocument?
    @ObservationIgnored var undoManager: UndoManager?
    @ObservationIgnored var fileURL: URL?

    var pdf: PDFDocument? { document?.pdf }
    var pageCount: Int { document?.pdf.pageCount ?? 0 }

    func bind(document: PDFFileDocument, undoManager: UndoManager?, fileURL: URL?) {
        let firstBind = self.document == nil
        self.document = document
        self.undoManager = undoManager
        self.fileURL = fileURL
        if firstBind {
            let stored = UserDefaults.standard.integer(forKey: Prefs.defaultDisplay)
            displayMode = (DisplayModeOption(rawValue: stored) ?? .continuous).mode
        }
    }

    /// Runs an undoable change against the document.
    func perform(_ name: String, refreshing page: PDFPage? = nil, _ change: (PDFDocument) -> Void) {
        guard let document, !document.pdf.isLocked else { return }
        document.apply(name, undoManager: undoManager, change)
        if let page { pdfView?.annotationsChanged(on: page) }
        pdfView?.layoutDocumentView()
        clampCurrentPage()
    }

    /// Keeps the current page valid after pages are removed (delete, undo of an insert…).
    /// Without this the header showed "Page 2 of 1" and page actions silently did nothing.
    func clampCurrentPage() {
        guard let pdf else { return }
        let last = max(0, pdf.pageCount - 1)
        if currentPageIndex > last { goToPage(last) }
    }

    func choose(_ tool: Tool) {
        guard tool != self.tool else { return }
        withAnimation(Motion.spring) { self.tool = tool }
        if tool != .select { flash(tool.hint, symbol: tool.symbol) }
        if tool == .signature && signatures.signature == nil { activeSheet = .signature }
    }

    func flash(_ text: String, symbol: String = "sparkles") {
        let toast = Toast(text: text, symbol: symbol)
        withAnimation(Motion.spring) { self.toast = toast }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.6))
            if self.toast?.id == toast.id {
                withAnimation(Motion.gentle) { self.toast = nil }
            }
        }
    }

    // MARK: Navigation

    func goToPage(_ index: Int) {
        guard let pdf, index >= 0, index < pdf.pageCount, let page = pdf.page(at: index) else { return }
        pdfView?.go(to: page)
        currentPageIndex = index
    }

    func nextPage() { goToPage(currentPageIndex + 1) }
    func previousPage() { goToPage(currentPageIndex - 1) }

    func zoomIn() { pdfView?.zoomIn(nil) }
    func zoomOut() { pdfView?.zoomOut(nil) }
    func actualSize() {
        pdfView?.autoScales = false
        pdfView?.scaleFactor = 1
    }
    func zoomToFit() { pdfView?.autoScales = true }
    func setZoom(_ factor: CGFloat) {
        pdfView?.autoScales = false
        pdfView?.scaleFactor = factor
    }

    // MARK: Search

    /// Puts the cursor in the toolbar search field (works on macOS 14, where SwiftUI has no API for it).
    func focusSearch() {
        guard let window = pdfView?.window ?? NSApp.keyWindow, let items = window.toolbar?.items else { return }
        for case let item as NSSearchToolbarItem in items {
            window.makeFirstResponder(item.searchField)
            item.beginSearchInteraction()
            return
        }
    }

    func runSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pdf, !query.isEmpty else { clearSearch(); return }
        let results = pdf.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
        let tint = InkColor.palette[0].nsColor.withAlphaComponent(0.55)
        results.forEach { $0.color = tint }
        withAnimation(Motion.spring) {
            searchResults = results
            searchIndex = 0
        }
        // Not animated: swapping the sidebar's List inside an animation crashes on macOS 14.
        sidebarMode = .search
        pdfView?.highlightedSelections = results
        if let first = results.first {
            reveal(first)
        } else {
            flash("No matches for “\(query)”", symbol: "magnifyingglass")
        }
    }

    func reveal(_ selection: PDFSelection) {
        pdfView?.go(to: selection)
        pdfView?.setCurrentSelection(selection, animate: true)
    }

    func nextResult() {
        guard !searchResults.isEmpty else { focusSearch(); return }
        searchIndex = (searchIndex + 1) % searchResults.count
        reveal(searchResults[searchIndex])
    }

    func previousResult() {
        guard !searchResults.isEmpty else { focusSearch(); return }
        searchIndex = (searchIndex - 1 + searchResults.count) % searchResults.count
        reveal(searchResults[searchIndex])
    }

    func clearSearch() {
        searchResults = []
        searchIndex = 0
        pdfView?.highlightedSelections = nil
        pdfView?.clearSelection()
        if sidebarMode == .search { sidebarMode = .thumbnails }
    }
}
