import SwiftUI
import PDFKit
import UniformTypeIdentifiers

enum CompressionLevel: String, CaseIterable, Identifiable {
    case light, balanced, strong
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var detail: String {
        switch self {
        case .light: return "Optimises images for screen. Text and vectors stay crisp."
        case .balanced: return "Re-encodes images as JPEG. A good default for sharing."
        case .strong: return "Turns every page into a compact image. Smallest file, text is no longer selectable."
        }
    }
}

enum AIScope: String, CaseIterable, Identifiable {
    case document, page, selection
    var id: String { rawValue }
    var title: String {
        switch self {
        case .document: return "Whole Document"
        case .page: return "This Page"
        case .selection: return "Selection"
        }
    }
}

extension EditorState {
    var baseName: String { fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled" }

    func printDocument() {
        pdfView?.print(with: NSPrintInfo.shared, autoRotate: true)
    }

    // MARK: Redaction

    var pendingRedactionCount: Int {
        guard let pdf else { return 0 }
        return (0..<pdf.pageCount).reduce(0) { total, i in
            total + (pdf.page(at: i)?.annotations.filter(Self.isRedaction).count ?? 0)
        }
    }

    /// Burns redactions in by rasterising affected pages, so the hidden content is gone from the file.
    func applyRedactions() {
        guard let pdf else { return }
        let targets = (0..<pdf.pageCount).filter { pdf.page(at: $0)?.annotations.contains(where: Self.isRedaction) == true }
        guard !targets.isEmpty else {
            flash("Nothing to redact yet — mark areas with the Redact tool first", symbol: "eye.slash")
            return
        }
        perform("Apply Redactions") { doc in
            for index in targets {
                guard let page = doc.page(at: index) else { continue }
                let marks = page.annotations.filter(Self.isRedaction)
                let areas = marks.map(\.bounds)
                let others = page.annotations.filter { !Self.isRedaction($0) }
                // Keep annotations that don't touch a redacted area; drop ones that might leak it.
                let keep = page.rotation == 0
                    ? others.filter { a in !areas.contains { $0.intersects(a.bounds) } }
                    : []
                page.annotations.forEach { page.removeAnnotation($0) }
                guard let flat = PageRenderer.rasterize(page, scale: 2.5, blackouts: areas) else { continue }
                PageRenderer.replace(index: index, in: doc, with: flat, moving: keep, from: page)
            }
        }
        flash("Redacted \(targets.count) page(s). Run OCR to make them searchable again.", symbol: "checkmark.shield")
    }

    // MARK: OCR

    /// Recognises text on the given pages and replaces them with searchable versions.
    /// Returns how many pages were made searchable and how many could not be read.
    @MainActor
    func runOCR(pages: [Int], accurate: Bool, skipPagesWithText: Bool, progress: @escaping (Double) -> Void) async -> (done: Int, failed: Int) {
        guard let pdf else { return (0, 0) }
        var replacements: [(Int, PDFPage)] = []
        var failed = 0
        for (step, index) in pages.enumerated() {
            defer { progress(Double(step + 1) / Double(max(pages.count, 1))) }
            guard let page = pdf.page(at: index) else { continue }
            if skipPagesWithText, OCRService.hasTextLayer(page) { continue }
            guard let image = PageRenderer.cgImage(for: page, scale: 3) else { failed += 1; continue }
            let lines: [OCRLine]
            do {
                lines = try await OCRService.recognize(image, accurate: accurate)
            } catch {
                failed += 1
                continue
            }
            // A blank page legitimately has no text; only a build failure counts as one.
            guard !lines.isEmpty else { continue }
            guard let searchable = OCRService.searchablePage(image: image, lines: lines, size: PageRenderer.displaySize(of: page)) else {
                failed += 1
                continue
            }
            replacements.append((index, searchable))
        }
        guard !replacements.isEmpty else { return (0, failed) }
        perform("Recognise Text") { doc in
            for (index, newPage) in replacements {
                guard let old = doc.page(at: index) else { continue }
                let keep = old.rotation == 0 ? old.annotations : []
                PageRenderer.replace(index: index, in: doc, with: newPage, moving: keep, from: old)
            }
        }
        return (replacements.count, failed)
    }

    // MARK: Export and compression

    func export(_ format: ExportFormat, pages: [Int], dpi: CGFloat, quality: CGFloat, includeImages: Bool) {
        guard let pdf, !pages.isEmpty else { return }
        if format.isImage {
            guard let folder = Panels.chooseFolder(prompt: "Export Here") else { return }
            var count = 0
            for i in pages {
                guard let page = pdf.page(at: i), let cg = PageRenderer.cgImage(for: page, scale: dpi / 72) else { continue }
                let rep = NSBitmapImageRep(cgImage: cg)
                let props: [NSBitmapImageRep.PropertyKey: Any] = format == .jpeg ? [.compressionFactor: quality] : [:]
                if let data = rep.representation(using: format.bitmapType, properties: props) {
                    try? data.write(to: folder.appendingPathComponent("\(baseName) – \(i + 1).\(format.ext)"))
                    count += 1
                }
            }
            flash("Exported \(count) image(s)", symbol: format.symbol)
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        } else {
            guard let url = Panels.save(name: "\(baseName).\(format.ext)", types: [format.utType]) else { return }
            do {
                let data = try ConversionService.data(for: format, pdf: pdf, pages: pages, includeImages: includeImages, title: baseName)
                try data.write(to: url)
                flash("Exported as \(format.title)", symbol: format.symbol)
            } catch {
                flash("Export failed: \(error.localizedDescription)", symbol: "exclamationmark.triangle")
            }
        }
    }

    /// Writes a compressed copy and returns (before, after) sizes in bytes.
    func compress(_ level: CompressionLevel, flattenAnnotations: Bool) -> (Int, Int)? {
        guard let pdf, let reserialized = pdf.dataRepresentation() else { return nil }
        // PDFKit rewrites files and often makes well-optimised ones bigger, so "before" must be
        // the real file on disk (only valid while the document has no unsaved edits).
        let onDisk: Data? = (document?.revision ?? 0) == 0 ? fileURL.flatMap { try? Data(contentsOf: $0) } : nil
        let original = onDisk ?? reserialized
        guard let url = Panels.save(name: "\(baseName) (compressed).pdf", types: [.pdf]) else { return nil }
        var options: [PDFDocumentWriteOption: Any] = [:]
        if flattenAnnotations { options[.burnInAnnotationsOption] = true }

        var output: Data?
        switch level {
        case .light:
            options[.optimizeImagesForScreenOption] = true
            output = pdf.dataRepresentation(options: options)
        case .balanced:
            options[.optimizeImagesForScreenOption] = true
            options[.saveImagesAsJPEGOption] = true
            output = pdf.dataRepresentation(options: options)
        case .strong:
            let out = PDFDocument()
            for i in 0..<pdf.pageCount {
                guard let page = pdf.page(at: i), let raster = PageRenderer.rasterize(page, scale: 1.5, quality: 0.55) else { continue }
                out.insert(raster, at: out.pageCount)
            }
            output = out.dataRepresentation()
        }
        // Never hand back a "compressed" copy that is bigger than what we started with.
        if level != .strong, !flattenAnnotations, let current = output, current.count >= original.count, let onDisk {
            output = onDisk
        }
        guard let output, (try? output.write(to: url)) != nil else { return nil }
        return (original.count, output.count)
    }

    // MARK: Properties and security

    func updateMetadata(title: String, author: String, subject: String, keywords: String) {
        perform("Edit Properties") { doc in
            var attributes = doc.documentAttributes ?? [:]
            attributes[PDFDocumentAttribute.titleAttribute] = title
            attributes[PDFDocumentAttribute.authorAttribute] = author
            attributes[PDFDocumentAttribute.subjectAttribute] = subject
            attributes[PDFDocumentAttribute.keywordsAttribute] = keywords
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            attributes[PDFDocumentAttribute.modificationDateAttribute] = Date()
            attributes[PDFDocumentAttribute.creatorAttribute] = "Vellum"
            doc.documentAttributes = attributes
        }
        flash("Properties saved", symbol: "checkmark.circle")
    }

    func applySecurity(_ settings: SecuritySettings) {
        document?.changeSecurity(settings, undoManager: undoManager)
        flash(settings.isProtected ? "Protection applies when you save" : "Protection removed",
              symbol: settings.isProtected ? "lock.fill" : "lock.open")
    }

    // MARK: Snapshots (named local versions, on top of the system's Versions browser)

    func saveSnapshot(named name: String) {
        guard let pdf else { return }
        do {
            try SnapshotStore.save(pdf, name: name, for: fileURL)
            flash("Snapshot “\(name)” saved", symbol: "clock.arrow.circlepath")
        } catch {
            flash("Couldn’t save snapshot", symbol: "exclamationmark.triangle")
        }
    }

    func restoreSnapshot(_ snapshot: VersionSnapshot) {
        guard let restored = PDFDocument(url: snapshot.url) else { return }
        document?.replaceContents(with: restored, actionName: "Restore Snapshot", undoManager: undoManager)
        pdfView?.layoutDocumentView()
        flash("Restored “\(snapshot.name)”", symbol: "clock.arrow.circlepath")
    }

    // MARK: Assistant

    func text(for scope: AIScope) -> String {
        switch scope {
        case .document: return pdf?.string ?? ""
        case .page: return pdf?.page(at: currentPageIndex)?.string ?? ""
        case .selection: return pdfView?.currentSelection?.string ?? ""
        }
    }

    @MainActor
    func ask(_ task: AITask, scope: AIScope, prompt: String) async {
        withAnimation(Motion.spring) {
            chat.append(ChatMessage(role: .user, text: prompt))
            aiBusy = true
        }
        let answer = await AIService.run(task, on: text(for: scope))
        withAnimation(Motion.spring) {
            aiBusy = false
            chat.append(ChatMessage(role: .assistant, text: answer))
        }
    }
}
