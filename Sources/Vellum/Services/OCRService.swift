import AppKit
import PDFKit
import Vision

struct OCRLine {
    let text: String
    /// Normalised Vision coordinates (origin bottom-left, 0…1).
    let box: CGRect
}

/// On-device text recognition with Vision, producing searchable pages.
enum OCRService {
    static func recognize(_ image: CGImage, accurate: Bool, languages: [String] = []) async throws -> [OCRLine] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = accurate ? .accurate : .fast
                request.usesLanguageCorrection = true
                if languages.isEmpty {
                    request.automaticallyDetectsLanguage = true
                } else {
                    request.recognitionLanguages = languages
                }
                do {
                    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
                    let lines = (request.results ?? []).compactMap { observation -> OCRLine? in
                        guard let candidate = observation.topCandidates(1).first else { return nil }
                        return OCRLine(text: candidate.string, box: observation.boundingBox)
                    }
                    continuation.resume(returning: lines)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// True when the page itself draws text (a real text layer, including an invisible OCR one).
    /// `PDFPage.string` can't be used for this: on macOS 13+ PDFKit recognises text in image-only
    /// scans on its own, so a pure scan looks like it "already has text".
    static func hasTextLayer(_ page: PDFPage) -> Bool {
        guard let pageRef = page.pageRef else { return false }

        // Fonts in the page resources mean the page was built with text.
        if let dictionary = pageRef.dictionary {
            var resources: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources {
                var fonts: CGPDFDictionaryRef?
                if CGPDFDictionaryGetDictionary(resources, "Font", &fonts), let fonts, CGPDFDictionaryGetCount(fonts) > 0 {
                    return true
                }
            }
        }

        // Otherwise look for text-showing operators in the page content.
        guard let table = CGPDFOperatorTableCreate() else { return false }
        defer { CGPDFOperatorTableRelease(table) }
        let found: CGPDFOperatorCallback = { _, info in
            info?.assumingMemoryBound(to: Bool.self).pointee = true
        }
        for name in ["Tj", "TJ", "'", "\""] { CGPDFOperatorTableSetCallback(table, name, found) }
        var hasText = false
        withUnsafeMutablePointer(to: &hasText) { pointer in
            let stream = CGPDFContentStreamCreateWithPage(pageRef)
            let scanner = CGPDFScannerCreate(stream, table, pointer)
            CGPDFScannerScan(scanner)
            CGPDFScannerRelease(scanner)
            CGPDFContentStreamRelease(stream)
        }
        return hasText
    }

    /// Draws the scan, then lays invisible text exactly over each recognised line,
    /// so the page looks unchanged but can be searched, selected and copied.
    static func searchablePage(image: CGImage, lines: [OCRLine], size: CGSize) -> PDFPage? {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        ctx.beginPDFPage(nil)
        ctx.draw(image, in: box)
        ctx.setTextDrawingMode(.invisible)

        for line in lines {
            let rect = CGRect(x: line.box.minX * size.width, y: line.box.minY * size.height,
                              width: line.box.width * size.width, height: line.box.height * size.height)
            guard rect.width > 1, rect.height > 1 else { continue }
            let font = NSFont(name: "Helvetica", size: rect.height * 0.86) ?? .systemFont(ofSize: rect.height * 0.86)
            let attributed = NSAttributedString(string: line.text, attributes: [.font: font])
            let ctLine = CTLineCreateWithAttributedString(attributed)
            let width = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
            ctx.saveGState()
            ctx.textMatrix = .identity
            ctx.translateBy(x: rect.minX, y: rect.minY + rect.height * 0.18)
            if width > 0 { ctx.scaleBy(x: rect.width / width, y: 1) }
            ctx.textPosition = .zero
            CTLineDraw(ctLine, ctx)
            ctx.restoreGState()
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return PDFDocument(data: data as Data)?.page(at: 0)
    }
}
