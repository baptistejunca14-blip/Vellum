import AppKit
import PDFKit
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable, Identifiable {
    case png, jpeg, tiff, text, rtf, docx, html, csv

    var id: String { rawValue }

    var title: String {
        switch self {
        case .png: return "PNG Images"
        case .jpeg: return "JPEG Images"
        case .tiff: return "TIFF Images"
        case .text: return "Plain Text"
        case .rtf: return "Rich Text"
        case .docx: return "Word Document"
        case .html: return "Web Page"
        case .csv: return "Spreadsheet (CSV)"
        }
    }

    var detail: String {
        switch self {
        case .png: return "Lossless, one file per page"
        case .jpeg: return "Small, one file per page"
        case .tiff: return "Archival, one file per page"
        case .text: return "Just the words"
        case .rtf: return "Keeps fonts and styling"
        case .docx: return "Opens in Word and Pages"
        case .html: return "Readable in any browser"
        case .csv: return "Tables for Excel and Numbers"
        }
    }

    var symbol: String {
        switch self {
        case .png, .jpeg: return "photo"
        case .tiff: return "photo.stack"
        case .text: return "doc.plaintext"
        case .rtf: return "doc.richtext"
        case .docx: return "doc.text"
        case .html: return "globe"
        case .csv: return "tablecells"
        }
    }

    var ext: String {
        switch self {
        case .text: return "txt"
        case .jpeg: return "jpg"
        default: return rawValue
        }
    }

    var isImage: Bool { [.png, .jpeg, .tiff].contains(self) }
    var utType: UTType { UTType(filenameExtension: ext) ?? .data }

    var bitmapType: NSBitmapImageRep.FileType {
        switch self {
        case .jpeg: return .jpeg
        case .tiff: return .tiff
        default: return .png
        }
    }
}

enum ConversionError: LocalizedError {
    case empty
    var errorDescription: String? { "There’s no text to export. Try Recognise Text first." }
}

enum ConversionService {
    // MARK: Import → PDF

    /// Opens a file picker, converts images and documents into one PDF and opens it.
    @MainActor
    static func createPDFFromFiles() {
        let urls = Panels.open(types: [.pdf, .image, .plainText, .rtf, .rtfd, .html, .docx],
                               multiple: true,
                               message: "Choose images or documents to combine into a PDF")
        guard !urls.isEmpty else { return }
        let doc = PDFDocument()
        for url in urls {
            for page in pages(from: url) { doc.insert(page, at: doc.pageCount) }
        }
        guard doc.pageCount > 0 else { NSSound.beep(); return }
        let name = urls.count == 1 ? urls[0].deletingPathExtension().lastPathComponent : "Combined"
        guard let destination = Panels.save(name: "\(name).pdf", types: [.pdf]), doc.write(to: destination) else { return }
        NSDocumentController.shared.openDocument(withContentsOf: destination, display: true) { _, _, _ in }
    }

    /// Pages for any supported file: PDFs are copied, images become pages, text documents are typeset.
    static func pages(from url: URL) -> [PDFPage] {
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        if type.conforms(to: .pdf), let doc = PDFDocument(url: url) {
            return (0..<doc.pageCount).compactMap { doc.page(at: $0)?.copy() as? PDFPage }
        }
        if type.conforms(to: .image), let image = NSImage(contentsOf: url) {
            return [PageRenderer.page(from: image)].compactMap { $0 }
        }
        if let attributed = try? NSAttributedString(url: url, options: [:], documentAttributes: nil),
           let data = pdfData(from: attributed),
           let doc = PDFDocument(data: data) {
            return (0..<doc.pageCount).compactMap { doc.page(at: $0)?.copy() as? PDFPage }
        }
        return []
    }

    /// Paginates rich text onto US Letter pages using the system's print pipeline.
    static func pdfData(from attributed: NSAttributedString) -> Data? {
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        let info = NSPrintInfo(dictionary: [.jobSavingURL: destination])
        info.jobDisposition = .save
        info.paperSize = NSSize(width: 612, height: 792)
        info.topMargin = 54
        info.bottomMargin = 54
        info.leftMargin = 60
        info.rightMargin = 60
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false

        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        textView.isVerticallyResizable = true
        textView.maxSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        textView.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textStorage?.setAttributedString(attributed)
        if let container = textView.textContainer { textView.layoutManager?.ensureLayout(for: container) }
        textView.sizeToFit()

        let operation = NSPrintOperation(view: textView, printInfo: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        guard operation.run() else { return nil }
        defer { try? FileManager.default.removeItem(at: destination) }
        return try? Data(contentsOf: destination)
    }

    // MARK: PDF → other formats

    static func data(for format: ExportFormat, pdf: PDFDocument, pages: [Int], includeImages: Bool, title: String) throws -> Data {
        switch format {
        case .text:
            let text = pages.compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n\n\u{000C}\n")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ConversionError.empty }
            return Data(text.utf8)
        case .rtf, .docx:
            let combined = NSMutableAttributedString()
            for i in pages {
                guard let page = pdf.page(at: i) else { continue }
                if combined.length > 0 { combined.append(NSAttributedString(string: "\n\n")) }
                combined.append(page.attributedString ?? NSAttributedString(string: page.string ?? ""))
            }
            guard combined.length > 0 else { throw ConversionError.empty }
            let type: NSAttributedString.DocumentType = format == .rtf ? .rtf : .officeOpenXML
            return try combined.data(from: NSRange(location: 0, length: combined.length),
                                     documentAttributes: [.documentType: type])
        case .html:
            return Data(html(for: pdf, pages: pages, includeImages: includeImages, title: title).utf8)
        case .csv:
            let csv = self.csv(for: pdf, pages: pages)
            guard !csv.isEmpty else { throw ConversionError.empty }
            return Data(csv.utf8)
        case .png, .jpeg, .tiff:
            return Data()
        }
    }

    static func html(for pdf: PDFDocument, pages: [Int], includeImages: Bool, title: String) -> String {
        func escape(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
        }
        var body = ""
        for i in pages {
            guard let page = pdf.page(at: i) else { continue }
            body += "<section class=\"page\"><p class=\"folio\">Page \(i + 1)</p>\n"
            if includeImages, let cg = PageRenderer.cgImage(for: page, scale: 1.5),
               let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
                body += "<img alt=\"Page \(i + 1)\" src=\"data:image/png;base64,\(png.base64EncodedString())\">\n"
            }
            let lines = (page.string ?? "").components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            body += lines.map { "<p>\(escape($0))</p>" }.joined(separator: "\n")
            body += "\n</section>\n"
        }
        return """
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escape(title))</title>
        <style>
        :root { color-scheme: light dark; }
        body { font: 17px/1.55 -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif; margin: 0; padding: 48px 20px; background: Canvas; color: CanvasText; }
        h1 { font-family: "New York", ui-serif, Georgia, serif; font-weight: 600; max-width: 760px; margin: 0 auto 32px; }
        .page { max-width: 760px; margin: 0 auto 56px; }
        .folio { font-size: 12px; letter-spacing: .08em; text-transform: uppercase; opacity: .55; }
        img { width: 100%; border-radius: 6px; box-shadow: 0 6px 24px rgba(0,0,0,.12); margin: 8px 0 20px; }
        p { margin: 0 0 .6em; }
        </style></head>
        <body><h1>\(escape(title))</h1>
        \(body)</body></html>
        """
    }

    /// Lines with two or more columns (separated by tabs or runs of spaces) become CSV rows.
    static func csv(for pdf: PDFDocument, pages: [Int]) -> String {
        func quote(_ cell: String) -> String {
            let needsQuotes = cell.contains(",") || cell.contains("\"") || cell.contains("\n")
            let escaped = cell.replacingOccurrences(of: "\"", with: "\"\"")
            return needsQuotes ? "\"\(escaped)\"" : escaped
        }
        var rows: [String] = []
        for i in pages {
            for line in (pdf.page(at: i)?.string ?? "").components(separatedBy: .newlines) {
                let cells = line
                    .replacingOccurrences(of: "\t", with: "  ")
                    .components(separatedBy: "  ")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                if cells.count >= 2 { rows.append(cells.map(quote).joined(separator: ",")) }
            }
        }
        return rows.joined(separator: "\n")
    }
}
