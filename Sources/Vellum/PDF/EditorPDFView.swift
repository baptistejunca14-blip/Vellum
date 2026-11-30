import AppKit
import PDFKit

/// PDFView that turns mouse gestures into annotations for the active tool.
final class EditorPDFView: PDFView {
    weak var editor: EditorState?

    private struct Hit {
        let page: PDFPage
        let point: CGPoint
    }

    private var dragPage: PDFPage?
    private var dragStart: CGPoint = .zero
    private var preview: PDFAnnotation?
    private var stroke: NSBezierPath?
    private var moving: (annotation: PDFAnnotation, original: CGRect, offset: CGPoint)?
    private var markupPending = false

    private func locate(_ event: NSEvent) -> Hit? {
        let location = convert(event.locationInWindow, from: nil)
        guard let page = page(for: location, nearest: true) else { return nil }
        return Hit(page: page, point: convert(location, to: page))
    }

    static func isMovable(_ annotation: PDFAnnotation) -> Bool {
        let type = (annotation.type ?? "").lowercased()
        return !(type == "widget" || type == "link" || type == "popup")
    }

    private static func rect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        guard let editor, let hit = locate(event) else {
            super.mouseDown(with: event)
            return
        }
        window?.makeFirstResponder(self)

        switch editor.tool {
        case .select:
            if let annotation = hit.page.annotation(at: hit.point), Self.isMovable(annotation) {
                editor.select(annotation)
                dragPage = hit.page
                moving = (annotation, annotation.bounds,
                          CGPoint(x: hit.point.x - annotation.bounds.minX, y: hit.point.y - annotation.bounds.minY))
            } else {
                editor.select(nil)
                super.mouseDown(with: event)
            }

        case .highlight, .underline, .strikeOut:
            markupPending = true
            super.mouseDown(with: event)
            // PDFView may track the whole drag inside mouseDown; if the button is up, finish now.
            if NSEvent.pressedMouseButtons & 1 == 0 { finishMarkup() }

        case .editText:
            editor.requestTextEdit(on: hit.page, at: hit.point)

        case .note:
            editor.addNote(on: hit.page, at: hit.point)

        case .ink:
            dragPage = hit.page
            let path = NSBezierPath()
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: hit.point)
            stroke = path

        default:
            dragPage = hit.page
            dragStart = hit.point
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let editor, let page = dragPage else {
            super.mouseDragged(with: event)
            return
        }
        let point = convert(convert(event.locationInWindow, from: nil), to: page)

        if let moving {
            var bounds = moving.original
            bounds.origin = CGPoint(x: point.x - moving.offset.x, y: point.y - moving.offset.y)
            moving.annotation.bounds = bounds
            annotationsChanged(on: page)
            return
        }

        switch editor.tool {
        case .ink:
            stroke?.line(to: point)
            updateInkPreview(on: page)
        case let tool where tool.isDragShape:
            updateFramePreview(Self.rect(dragStart, point), on: page)
        default:
            super.mouseDragged(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            dragPage = nil
            moving = nil
            stroke = nil
        }
        guard let editor, let page = dragPage else {
            super.mouseUp(with: event)
            finishMarkup()
            return
        }
        let point = convert(convert(event.locationInWindow, from: nil), to: page)

        if let moving {
            let newBounds = moving.annotation.bounds
            if newBounds != moving.original {
                editor.moveAnnotation(moving.annotation, from: moving.original, to: newBounds, on: page)
            }
            return
        }

        removePreview(from: page)

        switch editor.tool {
        case .ink:
            if let stroke, stroke.elementCount > 1 { editor.addInk(stroke, on: page) }
        case let tool where tool.isDragShape:
            var start = dragStart
            var end = point
            var frame = Self.rect(start, end)
            if frame.width < 6 && frame.height < 6 {
                // A click: use the tool's natural size, centred on the click.
                let size = tool.defaultSize
                frame = CGRect(x: dragStart.x - size.width / 2, y: dragStart.y - size.height / 2,
                               width: size.width, height: size.height)
                start = CGPoint(x: frame.minX, y: frame.midY)
                end = CGPoint(x: frame.maxX, y: frame.midY)
            }
            editor.commitShape(tool, rect: frame, start: start, end: end, on: page)
        default:
            super.mouseUp(with: event)
        }
    }

    private func finishMarkup() {
        guard markupPending else { return }
        markupPending = false
        guard let editor, editor.tool.isMarkup,
              let selection = currentSelection,
              let text = selection.string,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        editor.applyMarkup(selection)
        clearSelection()
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard let tool = editor?.tool else { return }
        if tool == .ink || tool.isDragShape {
            NSCursor.crosshair.set()
        } else if tool == .editText {
            NSCursor.iBeam.set()
        }
    }

    override func keyDown(with event: NSEvent) {
        if let editor {
            if event.keyCode == 53 { // Escape
                editor.choose(.select)
                editor.select(nil)
                return
            }
            if event.keyCode == 51 || event.keyCode == 117, let annotation = editor.selectedAnnotation {
                editor.delete(annotation)
                return
            }
        }
        super.keyDown(with: event)
    }

    // MARK: Live previews (never recorded in undo; removed before committing)

    private func removePreview(from page: PDFPage) {
        if let preview {
            preview.page?.removeAnnotation(preview)
            annotationsChanged(on: page)
        }
        preview = nil
    }

    private func updateInkPreview(on page: PDFPage) {
        guard let editor, let stroke, let copy = stroke.copy() as? NSBezierPath else { return }
        removePreview(from: page)
        let bounds = page.bounds(for: .mediaBox)
        copy.transform(using: AffineTransform(translationByX: -bounds.minX, byY: -bounds.minY))
        let annotation = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        annotation.add(copy)
        annotation.color = editor.ink.nsColor
        let border = PDFBorder()
        border.lineWidth = editor.lineWidth
        annotation.border = border
        page.addAnnotation(annotation)
        preview = annotation
        annotationsChanged(on: page)
    }

    private func updateFramePreview(_ rect: CGRect, on page: PDFPage) {
        removePreview(from: page)
        let annotation = PDFAnnotation(bounds: rect, forType: .square, withProperties: nil)
        annotation.color = NSColor.controlAccentColor
        annotation.interiorColor = NSColor.controlAccentColor.withAlphaComponent(0.08)
        let border = PDFBorder()
        border.lineWidth = 1.5
        border.style = .dashed
        border.dashPattern = [4, 3]
        annotation.border = border
        page.addAnnotation(annotation)
        preview = annotation
        annotationsChanged(on: page)
    }
}
