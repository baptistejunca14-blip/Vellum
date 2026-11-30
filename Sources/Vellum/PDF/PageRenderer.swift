import AppKit
import PDFKit

/// Rendering helpers: bitmaps, rasterised pages, vector flattening and page replacement.
enum PageRenderer {
    /// Size of the page as displayed (rotation applied).
    static func displaySize(of page: PDFPage, box: PDFDisplayBox = .mediaBox) -> CGSize {
        let size = page.bounds(for: box).size
        return page.rotation % 180 == 0 ? size : CGSize(width: size.height, height: size.width)
    }

    /// Renders a page to a bitmap. `blackouts` are rectangles in page space painted solid black.
    static func cgImage(for page: PDFPage, scale: CGFloat, box: PDFDisplayBox = .mediaBox, blackouts: [CGRect] = []) -> CGImage? {
        let size = displaySize(of: page, box: box)
        let width = max(1, Int(size.width * scale))
        let height = max(1, Int(size.height * scale))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.scaleBy(x: scale, y: scale)

        ctx.saveGState()
        page.draw(with: box, to: ctx)
        ctx.restoreGState()

        if !blackouts.isEmpty {
            ctx.saveGState()
            page.transform(ctx, for: box)
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            blackouts.forEach { ctx.fill($0.insetBy(dx: -1, dy: -1)) }
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }

    /// Replaces a page with a picture of itself — used for redaction and strong compression.
    static func rasterize(_ page: PDFPage, scale: CGFloat, blackouts: [CGRect] = [], quality: CGFloat? = nil) -> PDFPage? {
        guard let cg = cgImage(for: page, scale: scale, blackouts: blackouts) else { return nil }
        let size = displaySize(of: page)
        let image = NSImage(cgImage: cg, size: size)
        var options: [PDFPage.ImageInitializationOption: Any] = [
            .mediaBox: NSValue(rect: CGRect(origin: .zero, size: size)),
        ]
        if let quality { options[.compressionQuality] = quality }
        return PDFPage(image: image, options: options)
    }

    /// A page made from an image, scaled to fit within an A4-ish frame.
    static func page(from image: NSImage, maxSide: CGFloat = 842) -> PDFPage? {
        var size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let factor = min(1, maxSide / max(size.width, size.height))
        size = CGSize(width: size.width * factor, height: size.height * factor)
        return PDFPage(image: image, options: [.mediaBox: NSValue(rect: CGRect(origin: .zero, size: size))])
    }

    /// Draws `image` permanently onto a page while keeping the page's text and vectors.
    static func placeImage(_ image: NSImage, in frame: CGRect, onPageAt index: Int, of doc: PDFDocument) {
        guard let page = doc.page(at: index),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        // Lift annotations off so they stay editable, then put them back on the new page.
        let keep = page.rotation == 0 ? page.annotations : []
        keep.forEach { page.removeAnnotation($0) }
        guard let newPage = vectorCopy(of: page, drawing: { ctx in ctx.draw(cg, in: frame) }) else {
            keep.forEach { page.addAnnotation($0) }
            return
        }
        replace(index: index, in: doc, with: newPage, moving: keep, from: page)
    }

    /// Re-records a page into a fresh PDF page, optionally drawing extra content in page space.
    static func vectorCopy(of page: PDFPage, drawing extra: ((CGContext) -> Void)? = nil) -> PDFPage? {
        let size = displaySize(of: page)
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        ctx.beginPDFPage(nil)
        ctx.saveGState()
        page.draw(with: .mediaBox, to: ctx)
        ctx.restoreGState()
        if let extra {
            ctx.saveGState()
            page.transform(ctx, for: .mediaBox)
            extra(ctx)
            ctx.restoreGState()
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return PDFDocument(data: data as Data)?.page(at: 0)
    }

    /// Swaps in `newPage` and re-attaches the given annotations (shifted to the new origin).
    static func replace(index: Int, in doc: PDFDocument, with newPage: PDFPage, moving annotations: [PDFAnnotation], from oldPage: PDFPage) {
        let origin = oldPage.bounds(for: .mediaBox).origin
        for annotation in annotations where annotation.page === oldPage {
            oldPage.removeAnnotation(annotation)
        }
        doc.removePage(at: index)
        doc.insert(newPage, at: index)
        for annotation in annotations {
            annotation.bounds = annotation.bounds.offsetBy(dx: -origin.x, dy: -origin.y)
            newPage.addAnnotation(annotation)
        }
    }
}
