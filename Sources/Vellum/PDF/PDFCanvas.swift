import SwiftUI
import PDFKit

/// Hosts the PDFKit view inside SwiftUI and keeps it in sync with the editor.
struct PDFCanvas: NSViewRepresentable {
    @ObservedObject var document: PDFFileDocument
    let editor: EditorState
    let displayMode: PDFDisplayMode
    let displaysAsBook: Bool
    let canvas: CanvasStyle

    final class Coordinator {
        var tokens: [NSObjectProtocol] = []
        deinit { tokens.forEach { NotificationCenter.default.removeObserver($0) } }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> EditorPDFView {
        let view = EditorPDFView()
        view.autoScales = true
        view.displayMode = displayMode
        view.displayDirection = .vertical
        view.displaysAsBook = displaysAsBook
        view.displaysPageBreaks = true
        view.pageBreakMargins = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        view.pageShadowsEnabled = true
        view.backgroundColor = canvas.nsColor
        view.document = document.pdf
        view.editor = editor
        editor.pdfView = view

        let editor = self.editor
        let center = NotificationCenter.default
        context.coordinator.tokens = [
            center.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak view, weak editor] _ in
                MainActor.assumeIsolated {
                    guard let view, let editor, let page = view.currentPage, let doc = view.document else { return }
                    let index = doc.index(for: page)
                    if editor.currentPageIndex != index { editor.currentPageIndex = index }
                }
            },
            center.addObserver(forName: .PDFViewScaleChanged, object: view, queue: .main) { [weak view, weak editor] _ in
                MainActor.assumeIsolated {
                    guard let view, let editor else { return }
                    editor.scale = view.scaleFactor
                }
            },
        ]
        return view
    }

    func updateNSView(_ view: EditorPDFView, context: Context) {
        if view.document !== document.pdf {
            // The document was replaced (undo, restore, unlock). Keep the reader's place.
            let index = min(editor.currentPageIndex, max(0, document.pdf.pageCount - 1))
            view.document = document.pdf
            if let page = document.pdf.page(at: index) { view.go(to: page) }
            if editor.currentPageIndex != index {
                // Deferred: SwiftUI must not see state mutated during a view update.
                Task { @MainActor [editor] in editor.currentPageIndex = index }
            }
        }
        if view.displayMode != displayMode { view.displayMode = displayMode }
        if view.displaysAsBook != displaysAsBook { view.displaysAsBook = displaysAsBook }
        view.backgroundColor = canvas.nsColor
    }
}
