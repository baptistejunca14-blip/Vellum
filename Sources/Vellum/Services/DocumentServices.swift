import Foundation
import PDFKit
import CryptoKit
import Observation

// MARK: - Compare

struct DiffToken: Identifiable {
    enum Kind { case same, added, removed }
    let id = UUID()
    let text: String
    let kind: Kind
}

struct PageDiff: Identifiable {
    let id: Int
    let tokens: [DiffToken]
    var changes: Int { tokens.filter { $0.kind != .same }.count }
}

enum CompareService {
    static func compare(_ original: PDFDocument, _ revised: PDFDocument) -> [PageDiff] {
        let count = max(original.pageCount, revised.pageCount)
        return (0..<count).map { i in
            let a = words(original.page(at: i)?.string)
            let b = words(revised.page(at: i)?.string)
            return PageDiff(id: i, tokens: diff(a, b))
        }
    }

    private static func words(_ text: String?) -> [String] {
        (text ?? "").split(whereSeparator: { $0.isWhitespace }).map(String.init).prefix(1_500).map { $0 }
    }

    /// Word-level LCS diff, merged into runs.
    static func diff(_ a: [String], _ b: [String]) -> [DiffToken] {
        let n = a.count, m = b.count
        var table = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
                }
            }
        }
        var raw: [(String, DiffToken.Kind)] = []
        var i = 0, j = 0
        while i < n && j < m {
            if a[i] == b[j] {
                raw.append((a[i], .same)); i += 1; j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                raw.append((a[i], .removed)); i += 1
            } else {
                raw.append((b[j], .added)); j += 1
            }
        }
        while i < n { raw.append((a[i], .removed)); i += 1 }
        while j < m { raw.append((b[j], .added)); j += 1 }

        var merged: [DiffToken] = []
        var buffer: [String] = []
        var kind: DiffToken.Kind = .same
        for (word, k) in raw {
            if k != kind, !buffer.isEmpty {
                merged.append(DiffToken(text: buffer.joined(separator: " ") + " ", kind: kind))
                buffer = []
            }
            kind = k
            buffer.append(word)
        }
        if !buffer.isEmpty { merged.append(DiffToken(text: buffer.joined(separator: " "), kind: kind)) }
        return merged
    }
}

// MARK: - Preflight

struct PreflightItem: Identifiable {
    enum Status { case pass, warning, info }
    let id = UUID()
    let title: String
    let detail: String
    let status: Status
}

enum PreflightService {
    static func run(_ pdf: PDFDocument, security: SecuritySettings) -> [PreflightItem] {
        var items: [PreflightItem] = []
        let count = pdf.pageCount
        let attributes = pdf.documentAttributes ?? [:]

        items.append(.init(title: "PDF version \(pdf.majorVersion).\(pdf.minorVersion)",
                           detail: "\(count) page\(count == 1 ? "" : "s").", status: .info))

        let title = attributes[PDFDocumentAttribute.titleAttribute] as? String ?? ""
        let author = attributes[PDFDocumentAttribute.authorAttribute] as? String ?? ""
        items.append(title.isEmpty || author.isEmpty
            ? .init(title: "Metadata incomplete", detail: "Add a title and author in the Document inspector. PDF/A and screen readers rely on them.", status: .warning)
            : .init(title: "Metadata present", detail: "“\(title)” by \(author).", status: .pass))

        let sizes = Set((0..<count).compactMap { pdf.page(at: $0) }.map { page -> String in
            let s = PageRenderer.displaySize(of: page)
            return "\(Int(s.width.rounded()))×\(Int(s.height.rounded()))"
        })
        items.append(sizes.count <= 1
            ? .init(title: "Consistent page size", detail: sizes.first.map { "\($0) pt" } ?? "", status: .pass)
            : .init(title: "Mixed page sizes", detail: "Found \(sizes.count) sizes: \(sizes.sorted().prefix(4).joined(separator: ", ")). Print shops usually expect one.", status: .warning))

        let textless = (0..<count).filter { (pdf.page(at: $0)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        items.append(textless.isEmpty
            ? .init(title: "All pages have a text layer", detail: "Search, copy and accessibility will work.", status: .pass)
            : .init(title: "\(textless.count) page(s) without text", detail: "Likely scans. Run Recognise Text to make them searchable.", status: .warning))

        let encrypted = pdf.isEncrypted || security.isProtected
        items.append(encrypted
            ? .init(title: "Encrypted", detail: "PDF/A and PDF/X do not allow encryption.", status: .warning)
            : .init(title: "Not encrypted", detail: "Compatible with archival and print standards.", status: .pass))

        var annotationCount = 0, widgetCount = 0, redactions = 0
        for i in 0..<count {
            for a in pdf.page(at: i)?.annotations ?? [] {
                let type = (a.type ?? "").lowercased()
                if type == "widget" { widgetCount += 1 } else if type != "link" && type != "popup" { annotationCount += 1 }
                if a.contents == EditorState.redactionMarker { redactions += 1 }
            }
        }
        if redactions > 0 {
            items.append(.init(title: "\(redactions) redaction(s) not applied", detail: "Marked areas still contain the original content. Choose Document ▸ Apply Redactions.", status: .warning))
        }
        items.append(.init(title: "\(annotationCount) annotation(s), \(widgetCount) form field(s)",
                           detail: annotationCount > 0 ? "PDF/X print workflows usually expect annotations to be flattened. Use Compress ▸ Flatten." : "Nothing to flatten.",
                           status: annotationCount > 0 ? .info : .pass))

        items.append(pdf.outlineRoot == nil || pdf.outlineRoot?.numberOfChildren == 0
            ? .init(title: "No bookmarks", detail: "Long documents are easier to navigate with an outline. Press ⌘D on key pages.", status: .info)
            : .init(title: "Has bookmarks", detail: "\(pdf.outlineRoot?.numberOfChildren ?? 0) top-level entries.", status: .pass))

        items.append(.init(title: "About PDF/A and PDF/X",
                           detail: "These checks cover the common prerequisites. Full conformance (embedded fonts, output intents, colour profiles) needs a dedicated validator such as veraPDF.",
                           status: .info))
        return items
    }
}

// MARK: - Snapshots

struct VersionSnapshot: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let name: String
    let date: Date
    let size: Int
}

enum SnapshotStore {
    static func folder(for fileURL: URL?) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Vellum/Snapshots", isDirectory: true)
        let key = fileURL.map { url in
            SHA256.hash(data: Data(url.standardizedFileURL.path.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        } ?? "untitled"
        let dir = base.appendingPathComponent(key, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func save(_ pdf: PDFDocument, name: String, for fileURL: URL?) throws {
        guard let data = pdf.dataRepresentation() else { throw CocoaError(.fileWriteUnknown) }
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: "__", with: "_")
        let file = "\(Int(Date().timeIntervalSince1970))__\(safe).pdf"
        try data.write(to: folder(for: fileURL).appendingPathComponent(file))
    }

    static func list(for fileURL: URL?) -> [VersionSnapshot] {
        let dir = folder(for: fileURL)
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return urls.filter { $0.pathExtension == "pdf" }.compactMap { url in
            let stem = url.deletingPathExtension().lastPathComponent
            let parts = stem.components(separatedBy: "__")
            guard parts.count >= 2, let seconds = TimeInterval(parts[0]) else { return nil }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return VersionSnapshot(url: url, name: parts.dropFirst().joined(separator: "__"),
                                   date: Date(timeIntervalSince1970: seconds), size: size)
        }.sorted { $0.date > $1.date }
    }

    static func delete(_ snapshot: VersionSnapshot) {
        try? FileManager.default.removeItem(at: snapshot.url)
    }
}

// MARK: - Signature

struct Signature: Codable, Equatable {
    /// Strokes in a unit square, y pointing down (as drawn).
    var strokes: [[CGPoint]]
    /// Width ÷ height of the original drawing.
    var aspect: CGFloat
}

@Observable
final class SignatureStore {
    private static let key = "savedSignature"
    private(set) var signature: Signature?

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key) {
            signature = try? JSONDecoder().decode(Signature.self, from: data)
        }
    }

    func save(_ signature: Signature?) {
        self.signature = signature
        if let signature, let data = try? JSONEncoder().encode(signature) {
            UserDefaults.standard.set(data, forKey: Self.key)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.key)
        }
    }
}
