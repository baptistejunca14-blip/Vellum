import SwiftUI
import PDFKit

extension EditorState {
    static let redactionMarker = "Vellum · Pending redaction"

    static func isRedaction(_ annotation: PDFAnnotation) -> Bool {
        annotation.contents == redactionMarker
    }

    var author: String {
        let name = UserDefaults.standard.string(forKey: Prefs.author) ?? ""
        return name.isEmpty ? NSFullUserName() : name
    }

    private func sign(_ annotation: PDFAnnotation) {
        annotation.userName = author
        annotation.modificationDate = Date()
    }

    private func border(_ width: CGFloat) -> PDFBorder {
        let border = PDFBorder()
        border.lineWidth = width
        return border
    }

    private func add(_ annotation: PDFAnnotation, to page: PDFPage, name: String) {
        sign(annotation)
        perform(name, refreshing: page) { _ in page.addAnnotation(annotation) }
    }

    private func belongsToDocument(_ annotation: PDFAnnotation) -> Bool {
        guard let page = annotation.page, let pdf else { return false }
        return page.document === pdf
    }

    // MARK: Markup

    func applyMarkup(_ selection: PDFSelection) {
        let subtype: PDFAnnotationSubtype
        switch tool {
        case .underline: subtype = .underline
        case .strikeOut: subtype = .strikeOut
        default: subtype = .highlight
        }
        let color = subtype == .highlight ? ink.nsColor.withAlphaComponent(0.42) : ink.nsColor
        let lines = selection.selectionsByLine()
        var touched: [PDFPage] = []

        perform(tool.title) { _ in
            for line in lines {
                for page in line.pages {
                    let b = line.bounds(for: page)
                    guard b.width > 1, b.height > 1 else { continue }
                    let a = PDFAnnotation(bounds: b, forType: subtype, withProperties: nil)
                    a.color = color
                    a.quadrilateralPoints = [
                        NSValue(point: NSPoint(x: 0, y: b.height)),
                        NSValue(point: NSPoint(x: b.width, y: b.height)),
                        NSValue(point: NSPoint(x: 0, y: 0)),
                        NSValue(point: NSPoint(x: b.width, y: 0)),
                    ]
                    a.contents = line.string
                    sign(a)
                    page.addAnnotation(a)
                    touched.append(page)
                }
            }
        }
        touched.forEach { pdfView?.annotationsChanged(on: $0) }
    }

    func addNote(on page: PDFPage, at point: CGPoint) {
        let a = PDFAnnotation(bounds: CGRect(x: point.x - 11, y: point.y - 11, width: 22, height: 22),
                              forType: .text, withProperties: nil)
        a.iconType = .comment
        a.color = ink.nsColor
        a.contents = ""
        add(a, to: page, name: "Add Note")
        select(a)
        withAnimation(Motion.spring) {
            inspectorShown = true
            inspectorTab = .style
        }
        flash("Note pinned — write it in the inspector", symbol: "note.text")
    }

    func addInk(_ path: NSBezierPath, on page: PDFPage) {
        let pad = lineWidth * 2 + 2
        let bounds = path.bounds.insetBy(dx: -pad, dy: -pad)
        guard let local = path.copy() as? NSBezierPath else { return }
        local.transform(using: AffineTransform(translationByX: -bounds.minX, byY: -bounds.minY))
        let a = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        a.add(local)
        a.color = ink.nsColor
        a.border = border(lineWidth)
        add(a, to: page, name: "Draw")
    }

    // MARK: Shapes and placed objects

    func commitShape(_ tool: Tool, rect: CGRect, start: CGPoint, end: CGPoint, on page: PDFPage) {
        guard let pdf else { return }
        switch tool {
        case .rectangle, .oval:
            let a = PDFAnnotation(bounds: rect, forType: tool == .rectangle ? .square : .circle, withProperties: nil)
            a.color = ink.nsColor
            a.border = border(lineWidth)
            if fillShapes { a.interiorColor = ink.nsColor.withAlphaComponent(0.25) }
            add(a, to: page, name: tool.title)

        case .line, .arrow:
            let pad = lineWidth * 4 + 6
            let bounds = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                                width: abs(end.x - start.x), height: abs(end.y - start.y))
                .insetBy(dx: -pad, dy: -pad)
            let a = PDFAnnotation(bounds: bounds, forType: .line, withProperties: nil)
            a.startPoint = CGPoint(x: start.x - bounds.minX, y: start.y - bounds.minY)
            a.endPoint = CGPoint(x: end.x - bounds.minX, y: end.y - bounds.minY)
            if tool == .arrow { a.endLineStyle = .openArrow }
            a.color = ink.nsColor
            a.border = border(lineWidth)
            add(a, to: page, name: tool.title)

        case .freeText:
            let a = PDFAnnotation(bounds: rect, forType: .freeText, withProperties: nil)
            a.contents = "Text"
            a.font = NSFont.systemFont(ofSize: fontSize)
            a.fontColor = ink.id == "saffron" ? .black : ink.nsColor
            a.color = .clear
            add(a, to: page, name: "Add Text Box")
            select(a)
            inspectorShown = true
            inspectorTab = .style

        case .stamp:
            let a = PDFAnnotation(bounds: rect, forType: .freeText, withProperties: nil)
            a.contents = stamp.label
            // Size the label from the height, then shrink it until it fits the width, so a
            // wide word like "APPROVED" never wraps mid-word in a narrow stamp.
            var stampSize = max(11, rect.height * 0.42)
            let measured = (stamp.label as NSString)
                .size(withAttributes: [.font: NSFont.systemFont(ofSize: stampSize, weight: .heavy)]).width
            let available = max(1, rect.width - 16)
            if measured > available { stampSize = max(6, stampSize * available / measured) }
            a.font = NSFont.systemFont(ofSize: stampSize, weight: .heavy)
            a.fontColor = stamp.nsColor
            a.color = stamp.nsColor.withAlphaComponent(0.08)
            a.border = border(2.5)
            a.alignment = .center
            add(a, to: page, name: "Stamp")

        case .signature:
            placeSignature(in: rect, on: page)

        case .image:
            placeImage(in: rect, on: page)

        case .link:
            activeSheet = .link(LinkRequest(pageIndex: pdf.index(for: page), rect: rect))

        case .textField:
            let a = PDFAnnotation(bounds: rect, forType: .widget, withProperties: nil)
            a.widgetFieldType = .text
            a.fieldName = "Field \(formFieldCount + 1)"
            a.font = NSFont.systemFont(ofSize: 12)
            a.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.06)
            a.color = NSColor.systemBlue.withAlphaComponent(0.6)
            a.border = border(1)
            add(a, to: page, name: "Add Text Field")

        case .checkbox:
            let side = max(12, min(rect.width, rect.height))
            let box = CGRect(x: rect.minX, y: rect.minY, width: side, height: side)
            let a = PDFAnnotation(bounds: box, forType: .widget, withProperties: nil)
            a.widgetFieldType = .button
            a.widgetControlType = .checkBoxControl
            a.fieldName = "Checkbox \(formFieldCount + 1)"
            a.backgroundColor = NSColor.white
            a.color = NSColor.systemBlue.withAlphaComponent(0.6)
            a.border = border(1)
            a.buttonWidgetState = .offState
            add(a, to: page, name: "Add Checkbox")

        case .redact:
            let a = PDFAnnotation(bounds: rect, forType: .square, withProperties: nil)
            a.color = NSColor.black.withAlphaComponent(0.8)
            a.interiorColor = NSColor.black.withAlphaComponent(0.55)
            a.border = border(1)
            a.contents = Self.redactionMarker
            add(a, to: page, name: "Mark for Redaction")

        default:
            break
        }
    }

    var formFieldCount: Int {
        guard let pdf else { return 0 }
        return (0..<pdf.pageCount).reduce(0) { total, i in
            total + (pdf.page(at: i)?.annotations.filter { ($0.type ?? "").lowercased() == "widget" }.count ?? 0)
        }
    }

    func placeSignature(in rect: CGRect, on page: PDFPage) {
        guard let signature = signatures.signature else {
            activeSheet = .signature
            flash("Draw your signature first, then place it", symbol: "signature")
            return
        }
        // Fit the signature's aspect ratio inside the dragged frame.
        var r = rect
        let aspect = max(signature.aspect, 0.1)
        if r.width / max(r.height, 1) > aspect {
            let w = r.height * aspect
            r.origin.x += (r.width - w) / 2
            r.size.width = w
        } else {
            let h = r.width / aspect
            r.origin.y += (r.height - h) / 2
            r.size.height = h
        }

        let a = PDFAnnotation(bounds: r, forType: .ink, withProperties: nil)
        for stroke in signature.strokes where stroke.count > 1 {
            let path = NSBezierPath()
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: CGPoint(x: stroke[0].x * r.width, y: (1 - stroke[0].y) * r.height))
            for p in stroke.dropFirst() {
                path.line(to: CGPoint(x: p.x * r.width, y: (1 - p.y) * r.height))
            }
            a.add(path)
        }
        a.color = NSColor(srgbRed: 0.10, green: 0.16, blue: 0.42, alpha: 1)
        a.border = border(max(1.2, r.height / 40))
        a.contents = "Signed by \(author) on \(Date().formatted(date: .abbreviated, time: .shortened))"
        add(a, to: page, name: "Sign")
        flash("Signed", symbol: "signature")
    }

    func placeImage(in rect: CGRect, on page: PDFPage) {
        guard let pdf,
              let url = Panels.open(types: [.image], multiple: false, message: "Choose an image to place").first,
              let image = NSImage(contentsOf: url) else { return }

        var frame = rect
        let aspect = image.size.width / max(image.size.height, 1)
        if frame.width < 24 || frame.height < 24 {
            frame.size = CGSize(width: 220, height: 220 / max(aspect, 0.1))
        } else if frame.width / frame.height > aspect {
            let w = frame.height * aspect
            frame.origin.x += (frame.width - w) / 2
            frame.size.width = w
        } else {
            let h = frame.width / aspect
            frame.origin.y += (frame.height - h) / 2
            frame.size.height = h
        }

        let index = pdf.index(for: page)
        perform("Insert Image") { doc in
            PageRenderer.placeImage(image, in: frame, onPageAt: index, of: doc)
        }
        flash("Image placed", symbol: "photo")
    }

    func moveAnnotation(_ annotation: PDFAnnotation, from old: CGRect, to new: CGRect, on page: PDFPage) {
        annotation.bounds = old
        perform("Move", refreshing: page) { _ in annotation.bounds = new }
    }

    // MARK: Text editing (cover-and-replace, the approach PDF editors use for flattened text)

    func requestTextEdit(on page: PDFPage, at point: CGPoint) {
        guard let pdf,
              let line = page.selectionForLine(at: point),
              let text = line.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            flash("Click directly on a line of text to edit it", symbol: "character.cursor.ibeam")
            return
        }
        let bounds = line.bounds(for: page)
        var font = NSFont.systemFont(ofSize: max(8, bounds.height * 0.78))
        if let attributed = line.attributedString, attributed.length > 0,
           let found = attributed.attribute(.font, at: 0, effectiveRange: nil) as? NSFont {
            font = found
        }
        // Embedded fonts are often subset-prefixed ("ABCDEF+Garamond").
        let name = font.fontName.split(separator: "+").last.map(String.init) ?? font.fontName
        activeSheet = .textEdit(TextEditRequest(pageIndex: pdf.index(for: page), bounds: bounds,
                                                original: text, fontName: name, fontSize: font.pointSize))
    }

    func commitTextEdit(_ request: TextEditRequest, newText: String) {
        guard let page = pdf?.page(at: request.pageIndex) else { return }
        let cover = PDFAnnotation(bounds: request.bounds.insetBy(dx: -1.5, dy: -1.5), forType: .square, withProperties: nil)
        cover.color = .white
        cover.interiorColor = .white
        cover.border = border(0)

        let textBounds = CGRect(x: request.bounds.minX - 2, y: request.bounds.minY - 3,
                                width: max(request.bounds.width + 48, 80), height: request.bounds.height + 6)
        let text = PDFAnnotation(bounds: textBounds, forType: .freeText, withProperties: nil)
        text.contents = newText
        text.font = NSFont(name: request.fontName, size: request.fontSize) ?? .systemFont(ofSize: request.fontSize)
        text.fontColor = .black
        text.color = .clear
        sign(cover)
        sign(text)
        perform("Edit Text", refreshing: page) { _ in
            page.addAnnotation(cover)
            page.addAnnotation(text)
        }
    }

    func commitLink(_ request: LinkRequest, url: URL?, pageNumber: Int?) {
        guard let pdf, let page = pdf.page(at: request.pageIndex) else { return }
        let a = PDFAnnotation(bounds: request.rect, forType: .link, withProperties: nil)
        if let url {
            a.url = url
        } else if let n = pageNumber, let target = pdf.page(at: n - 1) {
            a.destination = PDFDestination(page: target, at: CGPoint(x: 0, y: target.bounds(for: .mediaBox).maxY))
        } else {
            return
        }
        a.border = border(0)
        add(a, to: page, name: "Add Link")
    }

    // MARK: Selection

    func select(_ annotation: PDFAnnotation?) {
        withAnimation(Motion.spring) { selectedAnnotation = annotation }
    }

    func delete(_ annotation: PDFAnnotation) {
        guard belongsToDocument(annotation), let page = annotation.page else { return }
        perform("Delete Annotation", refreshing: page) { _ in page.removeAnnotation(annotation) }
        if selectedAnnotation === annotation { select(nil) }
    }

    func updateAnnotation(_ annotation: PDFAnnotation, name: String, _ change: (PDFAnnotation) -> Void) {
        guard belongsToDocument(annotation) else { select(nil); return }
        perform(name, refreshing: annotation.page) { _ in
            change(annotation)
            annotation.modificationDate = Date()
        }
    }

    func recolor(_ annotation: PDFAnnotation, with ink: InkColor) {
        updateAnnotation(annotation, name: "Change Colour") { a in
            switch (a.type ?? "").lowercased() {
            case "highlight": a.color = ink.nsColor.withAlphaComponent(0.42)
            case "freetext": a.fontColor = ink.nsColor
            default: a.color = ink.nsColor
            }
        }
    }
}
