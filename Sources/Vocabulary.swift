// Your own names and terms, in a plain text file. They are hinted to the models that accept a hint
// (OpenRouter's `prompt`, Qwen3's context, the Clean Up model) and misheard spellings are replaced.
import Foundation

struct Vocabulary {
    struct Term { let text: String; let misheard: [String] }
    let terms: [Term]

    static let file = dataDir.appendingPathComponent("vocabulary.txt")
    static let template = """
    # Kunyu vocabulary: one name or term per line, spelled the way you want it written.
    # Kunyu hints these to the speech model and to Clean Up.
    # Add spellings the model gets wrong after "<-", separated by commas; Kunyu replaces them.
    # Lines starting with # are ignored. Examples (remove the # to use them):
    # Kunyu <- Kun Yu, Coon you, 昆语
    # Qwen <- QVAN, Kuwen
    # OpenRouter

    """

    /// Read fresh for each dictation: editing the file needs no restart.
    static func load() -> Vocabulary {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return Vocabulary(terms: []) }
        return parse(text)
    }

    static func parse(_ text: String) -> Vocabulary {
        var terms: [Term] = []
        for line in text.components(separatedBy: .newlines) {
            let l = line.trimmingCharacters(in: .whitespaces)
            guard !l.isEmpty, !l.hasPrefix("#") else { continue }
            let parts = l.components(separatedBy: "<-")
            let term = parts[0].trimmingCharacters(in: .whitespaces)
            guard !term.isEmpty else { continue }
            let misheard = parts.count > 1
                ? parts[1...].joined(separator: ",").split(whereSeparator: { $0 == "," || $0 == "，" })
                    .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != term }
                : []
            terms.append(Term(text: term, misheard: misheard))
        }
        return Vocabulary(terms: terms)
    }

    /// Creates the file with instructions if it doesn't exist yet.
    static func ensureFile() {
        guard !FileManager.default.fileExists(atPath: file.path) else { return }
        try? template.write(to: file, atomically: true, encoding: .utf8)
    }

    /// Terms for a model's context hint, capped so a huge list can't crowd out the audio.
    var hint: String? {
        var out: [String] = []
        var length = 0
        for t in terms.prefix(100) {
            length += t.text.count + 2
            if length > 800 { break }
            out.append(t.text)
        }
        return out.isEmpty ? nil : out.joined(separator: ", ")
    }

    var hintTerms: [String] { hint?.components(separatedBy: ", ") ?? [] }

    /// Misheard spellings → the term, and a term in the wrong case → its saved spelling.
    /// Whole words for Latin text; Chinese and Japanese have no spaces, so plain matches there.
    func apply(_ text: String) -> String {
        var t = text
        for term in terms {
            var spellings = term.misheard
            if term.text.count >= 3, !term.text.contains(where: isCJK) { spellings.append(term.text) }
            for wrong in spellings.sorted(by: { $0.count > $1.count }) {
                let escaped = NSRegularExpression.escapedPattern(for: wrong)
                let pattern = wrong.contains(where: isCJK) ? escaped : "(?<![\\p{L}\\p{N}])\(escaped)(?![\\p{L}\\p{N}])"
                t = replacing(t, pattern, options: [.caseInsensitive]) { _, _ in term.text }
            }
        }
        return t
    }

    /// For the Clean Up prompt.
    var cleanupPrompt: String {
        guard let hint else { return "" }
        return "\n\nVocabulary: the speaker uses these names and terms. When a word in the transcript is clearly "
            + "meant to be one of them, spell it exactly like this: \(hint)"
    }
}
