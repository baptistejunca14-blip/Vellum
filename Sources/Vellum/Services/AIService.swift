import Foundation
import NaturalLanguage
#if canImport(FoundationModels)
import FoundationModels
#endif

enum RewriteTone: String, CaseIterable, Identifiable {
    case concise, formal, friendly, plain
    var id: String { rawValue }
    var title: String {
        switch self {
        case .concise: return "Concise"
        case .formal: return "Formal"
        case .friendly: return "Friendly"
        case .plain: return "Plain Language"
        }
    }
}

enum AITask {
    case summarize
    case ask(String)
    case extract
    case rewrite(RewriteTone)
}

/// Uses Apple's on-device foundation model when available (macOS 26 with Apple Intelligence),
/// and falls back to on-device NaturalLanguage techniques otherwise. Nothing leaves the Mac.
enum AIService {
    static var hasLanguageModel: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    static var engineName: String { hasLanguageModel ? "Apple Intelligence" : "On-device essentials" }

    static func run(_ task: AITask, on text: String) async -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            return "There’s no selectable text here yet. If this is a scan, run **Recognise Text** first."
        }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), hasLanguageModel {
            if let answer = try? await FoundationEngine.run(task, text: clean) { return answer }
        }
        #endif
        return LocalEngine.run(task, text: clean)
    }
}

#if canImport(FoundationModels)
@available(macOS 26.0, *)
private enum FoundationEngine {
    /// Roughly what fits in the on-device context window alongside instructions and the answer.
    static let budget = 7_000

    static let persona = """
    You are a careful reading assistant inside a PDF app. Answer only from the provided document text. \
    If the answer is not in the text, say so. Be clear and brief. Use short paragraphs or bullet points.
    """

    static func run(_ task: AITask, text: String) async throws -> String {
        switch task {
        case .summarize:
            let chunks = chunk(text)
            if chunks.count == 1 {
                return try await respond("Summarise this document in 4–6 bullet points, then one sentence on its purpose.\n\n\(chunks[0])")
            }
            var partials: [String] = []
            for part in chunks.prefix(8) {
                partials.append(try await respond("Summarise this section in 3 bullet points.\n\n\(part)"))
            }
            return try await respond("These are summaries of consecutive sections of one document. Merge them into 5–7 bullet points, then one sentence on its purpose.\n\n\(partials.joined(separator: "\n\n"))")
        case .ask(let question):
            let context = LocalEngine.relevantPassage(for: question, in: text, limit: budget)
            return try await respond("Document text:\n\(context)\n\nQuestion: \(question)")
        case .extract:
            return try await respond("List the key facts in this text as bullet groups: People, Organisations, Dates and deadlines, Amounts, Action items. Omit empty groups.\n\n\(String(text.prefix(budget)))")
        case .rewrite(let tone):
            return try await respond("Rewrite the following text in a \(tone.title.lowercased()) tone. Keep the meaning. Return only the rewritten text.\n\n\(String(text.prefix(budget)))")
        }
    }

    static func respond(_ prompt: String) async throws -> String {
        let session = LanguageModelSession(instructions: persona)
        return try await session.respond(to: prompt).content
    }

    static func chunk(_ text: String) -> [String] {
        guard text.count > budget else { return [text] }
        var chunks: [String] = []
        var current = ""
        for paragraph in text.components(separatedBy: "\n") {
            if current.count + paragraph.count > budget, !current.isEmpty {
                chunks.append(current)
                current = ""
            }
            current += paragraph + "\n"
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }
}
#endif

/// Classic NLP that works on every Mac: extractive summaries, keyword QA and entity extraction.
enum LocalEngine {
    private static let stopwords: Set<String> = [
        "the", "and", "for", "that", "with", "this", "from", "are", "was", "were", "have", "has", "had", "will",
        "shall", "would", "could", "should", "their", "there", "which", "what", "when", "where", "who", "whom",
        "into", "than", "then", "them", "they", "your", "you", "our", "its", "his", "her", "not", "but", "all",
        "any", "can", "may", "also", "such", "these", "those", "been", "being", "about", "upon", "each", "other",
    ]

    static func run(_ task: AITask, text: String) -> String {
        switch task {
        case .summarize:
            let picks = topSentences(in: text, count: 5)
            guard !picks.isEmpty else { return "I couldn’t find enough sentences to summarise." }
            return "**Key points**\n" + picks.map { "• \($0)" }.joined(separator: "\n")
        case .ask(let question):
            let passage = relevantSentences(for: question, in: text, count: 3)
            guard !passage.isEmpty else { return "I couldn’t find anything about that in the document." }
            return "**Most relevant passages**\n" + passage.map { "• \($0)" }.joined(separator: "\n")
        case .extract:
            return extract(from: text)
        case .rewrite:
            return "Rewriting needs Apple Intelligence (macOS 26 or later with Apple Intelligence turned on in System Settings)."
        }
    }

    static func sentences(in text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<text.endIndex)
            .map { text[$0].replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces) }
            .filter { $0.count > 25 && $0.count < 400 }
    }

    static func words(in text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<text.endIndex)
            .map { text[$0].lowercased() }
            .filter { $0.count > 2 && !stopwords.contains($0) }
    }

    static func topSentences(in text: String, count: Int) -> [String] {
        let all = sentences(in: text)
        var frequency: [String: Int] = [:]
        words(in: text).forEach { frequency[$0, default: 0] += 1 }
        let scored = all.enumerated().map { offset, sentence -> (Int, Double) in
            let w = words(in: sentence)
            let score = w.reduce(0.0) { $0 + Double(frequency[$1] ?? 0) } / Double(max(w.count, 1))
            let positionBoost = offset < 3 ? 1.25 : 1.0
            return (offset, score * positionBoost)
        }
        let best = scored.sorted { $0.1 > $1.1 }.prefix(count).map(\.0).sorted()
        return best.map { all[$0] }
    }

    static func relevantSentences(for question: String, in text: String, count: Int) -> [String] {
        let keys = Set(words(in: question))
        guard !keys.isEmpty else { return [] }
        let scored = sentences(in: text).map { s -> (String, Int) in
            (s, Set(words(in: s)).intersection(keys).count)
        }
        return scored.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.prefix(count).map(\.0)
    }

    static func relevantPassage(for question: String, in text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let picks = relevantSentences(for: question, in: text, count: 40)
        let joined = picks.joined(separator: " ")
        return joined.isEmpty ? String(text.prefix(limit)) : String(joined.prefix(limit))
    }

    static func extract(from text: String) -> String {
        var people = Set<String>(), places = Set<String>(), orgs = Set<String>()
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        let options: NLTagger.Options = [.omitWhitespace, .omitPunctuation, .joinNames]
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType, options: options) { tag, range in
            let value = String(text[range])
            switch tag {
            case .personalName?: people.insert(value)
            case .placeName?: places.insert(value)
            case .organizationName?: orgs.insert(value)
            default: break
            }
            return true
        }

        var dates = [String](), links = [String](), phones = [String](), addresses = [String]()
        let types: NSTextCheckingResult.CheckingType = [.date, .link, .phoneNumber, .address]
        if let detector = try? NSDataDetector(types: types.rawValue) {
            let ns = text as NSString
            for match in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let value = ns.substring(with: match.range)
                switch match.resultType {
                case .date: dates.append(value)
                case .link: links.append(value)
                case .phoneNumber: phones.append(value)
                case .address: addresses.append(value.replacingOccurrences(of: "\n", with: ", "))
                default: break
                }
            }
        }

        func section(_ title: String, _ items: [String]) -> String? {
            var seen = Set<String>()
            let unique = items.filter { seen.insert($0).inserted }.prefix(12)
            guard !unique.isEmpty else { return nil }
            return "**\(title)**\n" + unique.map { "• \($0)" }.joined(separator: "\n")
        }
        let sections = [
            section("People", people.sorted()),
            section("Organisations", orgs.sorted()),
            section("Places", places.sorted()),
            section("Dates", dates),
            section("Links & email", links),
            section("Phone numbers", phones),
            section("Addresses", addresses),
        ].compactMap { $0 }
        return sections.isEmpty ? "I didn’t find names, dates or contact details in this text." : sections.joined(separator: "\n\n")
    }
}
