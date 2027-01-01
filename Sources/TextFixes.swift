// Deterministic transcript fixes: no model, no network. Ideas from Hex (github.com/anomalyco/hex, MIT).
//   scrub:  removes what speech models invent (subtitle credits, an echoed vocabulary list).
//   polish: fillers and stutters (only when no Clean Up ran), vocabulary spellings, tech terms, Chinese spacing.
import Foundation
import NaturalLanguage

// MARK: - Helpers

/// Replaces every match of `pattern`; `with` gets the match and the whole string.
func replacing(_ text: String, _ pattern: String, options: NSRegularExpression.Options = [],
               with transform: (NSTextCheckingResult, NSString) -> String) -> String {
    guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return text }
    let ns = text as NSString
    var out = ""
    var last = 0
    for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
        out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
        out += transform(m, ns)
        last = m.range.location + m.range.length
    }
    return out + ns.substring(from: last)
}

func isCJK(_ c: Character) -> Bool {
    guard let v = c.unicodeScalars.first?.value else { return false }
    return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x20000...0x2A6DF).contains(v)
        || (0xF900...0xFAFF).contains(v) || (0x3040...0x30FF).contains(v)  // Han, Hiragana, Katakana
}

let fullWidthPunctuation: Set<Character> = ["，", "。", "！", "？", "；", "：", "、", "（", "）", "《", "》", "「", "」",
                                            "『", "』", "【", "】"]

/// Whether the text is mostly German: "um" and "er" are real words there, not fillers.
func isGerman(_ text: String, language: String?) -> Bool {
    if let language, !language.isEmpty { return language == "de" }
    let r = NLLanguageRecognizer()
    r.processString(text)
    return r.dominantLanguage == .german
}

// MARK: - Scrub (right after transcription)

/// Credits models trained on subtitled video append on a trailing pause. Removed only at the very end.
let subtitleCredits = [
    "Thanks for watching", "Thank you for watching", "Thank you so much for watching",
    "Subtitles by the Amara.org community", "Untertitel der Amara.org-Community",
    "Untertitel im Auftrag des ZDF", "Untertitel im Auftrag des ZDF für funk", "Untertitelung des ZDF für funk",
    "Untertitel von Stephanie Geiges", "Vielen Dank fürs Zuschauen", "Danke fürs Zuschauen",
    "谢谢观看", "謝謝觀看", "感谢观看", "感謝觀看", "谢谢大家收看", "謝謝大家收看", "感谢收看", "感謝收看",
    "字幕由 Amara.org 社区提供", "字幕由 Amara.org 社群提供", "请不吝点赞 订阅 转发 打赏支持明镜与点点栏目",
    "請不吝點讚 訂閱 轉發 打賞支持明鏡與點點欄目", "未完待续", "未完待續", "优优独播剧场", "優優獨播劇場",
    "中文字幕 YoYo Television Series Exclusive",
]

/// Letter-or-digit runs, lowercased, with their ranges; each Han character is its own token.
func tokens(_ text: String) -> [(range: Range<String.Index>, token: String)] {
    var out: [(Range<String.Index>, String)] = []
    var start: String.Index?
    var i = text.startIndex
    while i < text.endIndex {
        let c = text[i]
        let next = text.index(after: i)
        if isCJK(c) {
            if let s = start { out.append((s..<i, text[s..<i].lowercased())); start = nil }
            out.append((i..<next, String(c)))
        } else if c.isLetter || c.isNumber {
            if start == nil { start = i }
        } else if let s = start {
            out.append((s..<i, text[s..<i].lowercased())); start = nil
        }
        i = next
    }
    if let s = start { out.append((s..<text.endIndex, text[s...].lowercased())) }
    return out
}

/// `text` without the subtitle credits it ends with.
func stripCredits(_ text: String) -> String {
    let toks = tokens(text)
    let credits = subtitleCredits.map { tokens($0).map(\.token) }
    var end = toks.count
    var found = true
    while found {
        found = false
        for c in credits where c.count <= end && toks[(end - c.count)..<end].map(\.token) == c {
            end -= c.count
            found = true
            break
        }
    }
    guard end < toks.count else { return text }
    let cut = end == 0 ? text.startIndex : toks[end].range.lowerBound
    return String(text[..<cut]).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines
        .union(CharacterSet(charactersIn: ",;:-–—，；：、")))
}

/// Whisper and Qwen3 sometimes read the vocabulary hint back on silence. Removes that list when it is
/// the whole text, or stands at its start or end. Only lists of two or more terms, in their saved order.
func stripPromptEcho(_ text: String, terms: [String]) -> String {
    guard terms.count >= 2 else { return text }
    let sep = #"[\s,，、;；.。:：]+"#
    let list = terms.map(NSRegularExpression.escapedPattern(for:)).joined(separator: sep)
    let prefix = #"(?:vocabulary|glossary|keywords|terms|词汇|词表|热词)?[\s:：]*"#
    var out = replacing(text, "^\\s*\(prefix)\(list)[\\s,，、;；.。:：]*", options: [.caseInsensitive]) { _, _ in "" }
    out = replacing(out, "[\\s,，、;；:：]*\(prefix)\(list)[\\s,，、;；.。:：]*$", options: [.caseInsensitive]) { _, _ in "" }
    // A transcript made of nothing but saved terms, two or more of them, is an echo too.
    let clauses = out.components(separatedBy: CharacterSet(charactersIn: ",，、;；.。\n"))
        .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
    let lower = Set(terms.map { $0.lowercased() })
    if clauses.count >= 2, clauses.allSatisfy(lower.contains) { return "" }
    return out.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// What to do with a transcript before anything else sees it.
func scrub(_ text: String, terms: [String]) -> String {
    stripCredits(stripPromptEcho(text, terms: terms))
}

// MARK: - Fillers and stutters (only when no Clean Up model ran)

/// `um` → `[Uu]m`: lowercase, or with only its first letter capitalized ("UM" stays).
private func wordPattern(_ words: [String]) -> String {
    words.sorted { $0.count > $1.count }.map { w in
        let first = String(w.prefix(1))
        return "[\(first)\(first.uppercased())]" + NSRegularExpression.escapedPattern(for: String(w.dropFirst()))
    }.joined(separator: "|")
}

let englishFillers = ["um", "umm", "uh", "uhh", "er", "erm"]
let sharedFillers = ["ah", "hm", "hmm", "äh", "ähm", "öh", "öhm"]

/// Removes hesitation sounds: um, uh, äh, hmm…, and 嗯/呃/额 when they stand alone as a clause.
func removeFillers(_ text: String, german: Bool) -> String {
    let words = (german ? [] : englishFillers) + sharedFillers
    let boundary = #"[\p{L}\p{N}'’\-]"#
    let pattern = "(?<!\(boundary))(\(wordPattern(words)))(?!\(boundary))(\\s*(?:,|…|\\.\\.\\.|[.!?](?=\\s|$)))?"
    var capitalizeNext = false
    var out = ""
    guard let re = try? NSRegularExpression(pattern: pattern) else { return text }
    let ns = text as NSString
    var last = 0
    func append(_ s: String) {
        guard capitalizeNext, let i = s.firstIndex(where: { $0.isLetter }) else { out += s; return }
        out += s[..<i] + s[i].uppercased() + s[s.index(after: i)...]
        capitalizeNext = false
    }
    for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
        append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
        let before = out.trimmingCharacters(in: .whitespaces)
        let atStart = before.isEmpty || ".!?\n。！？".contains(before.last!)
        let filler = ns.substring(with: m.range(at: 1))
        let trailing = m.range(at: 2).location == NSNotFound ? "" : ns.substring(with: m.range(at: 2))
        // A sentence's full stop stays unless the filler was the whole sentence; spaces are tidied below.
        if !atStart, let p = trailing.trimmingCharacters(in: .whitespaces).first, ".!?".contains(p),
           !trailing.contains("...") {
            out += String(p)
        } else if atStart, filler.first!.isUppercase {
            capitalizeNext = true  // "Um, so we…" → "So we…"
        }
        last = m.range.location + m.range.length
    }
    append(ns.substring(from: last))
    var t = out
    // Chinese: a clause that is only 嗯/呃/额.
    t = replacing("\u{2}" + t, #"(?<=[\u0002，,、。！!？?；;：:\s])(?:嗯|呃|额)+\s*(?:[，,、…]+\s*|(?=[。.！!？?；;]|$))"#) { _, _ in "" }
    t.removeFirst()
    return tidyPunctuation(t)
}

/// Spaces and commas left behind by removed words.
func tidyPunctuation(_ text: String) -> String {
    var t = text
    let fixes: [(String, String)] = [(#"[ \t]{2,}"#, " "), (#"[ \t]+([,.!?;:])"#, "$1"),
                                     (#"[，,][ \t]*(?=[.!?。！？])"#, ""), (#",{2,}"#, ","), (#"，{2,}"#, "，"),
                                     (#"(^|\n)[ \t]*[,，、][ \t]*"#, "$1"), (#"([.!?。！？])[ \t]*[,，、]"#, "$1")]
    for (p, r) in fixes {
        t = (try? NSRegularExpression(pattern: p))?.stringByReplacingMatches(
            in: t, range: NSRange(location: 0, length: (t as NSString).length), withTemplate: r) ?? t
    }
    t = t.trimmingCharacters(in: .whitespacesAndNewlines)
    // Only punctuation left: nothing was said.
    return t.contains(where: { $0.isLetter || $0.isNumber }) ? t : ""
}

/// Words people stutter on. Words that really repeat ("had had", "that that", "das das") are not listed.
let stutterWords = ["a", "an", "the", "i", "to", "of", "and", "but", "or", "with", "we", "they", "he", "she",
                    "my", "our", "your", "this", "if"]
let germanStutterWords = ["ich", "und", "wir", "ein", "eine", "zu", "mit", "aber"]

/// "the the house" → "the house", "a... A plan" → "a plan", "我我觉得" → "我觉得".
func removeStutters(_ text: String, german: Bool) -> String {
    let list = (german ? germanStutterWords : stutterWords).joined(separator: "|")
    let b = #"[\p{L}\p{N}'’\-]"#
    var t = replacing(text, "(?<!\(b))(\(list))(?:(?:\\s+|(?:\\.\\.\\.|…)\\s*)\\1)+(?!\(b))",
                      options: [.caseInsensitive]) { m, ns in ns.substring(with: m.range(at: 1)) }
    t = replacing(t, "(我|就|这)\\1+") { m, ns in ns.substring(with: m.range(at: 1)) }
    return t
}

// MARK: - Tech terms, vocabulary spellings, Chinese spacing (always)

/// Words whose lowercase form is not an ordinary word, in their usual spelling.
let techTerms: [String: String] = Dictionary(uniqueKeysWithValues: [
    "API", "JSON", "URL", "HTTP", "HTTPS", "HTML", "CSS", "SQL", "PDF", "CLI", "SDK", "LLM", "GPU", "CPU", "PR",
    "UI", "UX", "iOS", "macOS", "iPhone", "iPad", "GitHub", "GitLab", "OpenAI", "ChatGPT", "JavaScript",
    "TypeScript", "YouTube", "LinkedIn", "OpenRouter", "Xcode", "npm", "Wi-Fi", "SwiftUI", "PostgreSQL",
].map { ($0.lowercased().replacingOccurrences(of: "-", with: ""), $0) })

/// Acronyms that take a plural "s": APIs, PRs, URLs.
private func techSpelling(_ word: String) -> String? {
    let lower = word.lowercased()
    if let t = techTerms[lower] { return t }
    if lower.hasSuffix("s"), let t = techTerms[String(lower.dropLast())], t == t.uppercased() { return t + "s" }
    return nil
}

/// "github" → "GitHub", "apis" → "APIs", "a p i" → "API". Leaves URLs, paths and addresses alone.
func fixTechTerms(_ text: String, extra: [String] = []) -> String {
    let extraMap = Dictionary(extra.map { ($0.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
    func spelling(_ joined: String) -> String? {
        guard joined.count >= 2 else { return nil }
        if let t = techSpelling(joined), t.count == joined.count || t.hasSuffix("s") { return t }
        return extraMap[joined.lowercased()]
    }
    // Letters spoken one at a time: "a p i", "A. P. I.", "a.p.i.".
    var t = replacing(text, #"(?<![\p{L}\p{N}])[A-Za-z](?:\.?[ ]?[A-Za-z](?![\p{L}\p{N}])){1,7}\.?"#) { m, ns in
        let run = ns.substring(with: m.range)
        let letters = run.filter(\.isLetter).map(String.init)
        guard !letters.allSatisfy({ ["a", "i"].contains($0.lowercased()) }) else { return run }
        // The longest listed stretch wins: "a p r" → "a PR".
        for len in stride(from: letters.count, through: 2, by: -1) {
            for s in 0...(letters.count - len) {
                let joined = letters[s..<(s + len)].joined().lowercased()
                guard let word = spelling(joined), word.filter(\.isLetter).count == len else { continue }
                let before = letters[..<s].joined(separator: " ")
                let after = letters[(s + len)...].joined(separator: " ")
                return [before, word, after].filter { !$0.isEmpty }.joined(separator: " ")
            }
        }
        return run
    }
    t = replacing(t, #"(?<![\p{L}\p{N}_./\\@-])[\p{L}][\p{L}\p{N}-]*(?![\p{L}\p{N}_/\\@:-])(?!\.[\p{L}\p{N}])"#) { m, ns in
        let w = ns.substring(with: m.range)
        return techSpelling(w.replacingOccurrences(of: "-", with: "")).flatMap { $0 == w ? nil : $0 } ?? w
    }
    return t
}

/// Removes the spaces Chinese and Japanese don't write, and makes punctuation after Han full-width.
/// Spaces between Chinese and a Latin word or a number stay; Korean is left alone.
func fixCJKSpacing(_ text: String) -> String {
    let half: [Character: Character] = [",": "，", "?": "？", "!": "！", ";": "；", ":": "："]
    var c = Array(text)
    for i in c.indices where i > 0 && isCJK(c[i - 1]) {
        let next: Character? = i + 1 < c.count ? c[i + 1] : nil
        if let f = half[c[i]], next.map({ $0 == " " || isCJK($0) || $0.isNewline }) ?? true { c[i] = f }
        else if c[i] == ".", next.map({ $0 == " " || isCJK($0) || $0.isNewline }) ?? true,
                !(i > 1 && c[i - 2] == ".") && next != "." { c[i] = "。" }
    }
    var out: [Character] = []
    var i = 0
    while i < c.count {
        if c[i] == " " || c[i] == "\t" {
            var j = i
            while j < c.count, c[j] == " " || c[j] == "\t" { j += 1 }
            let prev = out.last, next = j < c.count ? c[j] : nil
            let drop = (prev.map(isCJK) ?? false) && (next.map(isCJK) ?? false)
                || prev.map(fullWidthPunctuation.contains) ?? false || next.map(fullWidthPunctuation.contains) ?? false
            if !drop { out.append(contentsOf: c[i..<j]) }
            i = j
        } else {
            out.append(c[i]); i += 1
        }
    }
    return String(out)
}

/// Everything deterministic that runs after transcription (and after Clean Up, if it ran).
/// `tidy`: also remove fillers and stutters; only when no Clean Up model handled them.
func polish(_ text: String, vocabulary: Vocabulary, tidy: Bool, language: String?) -> String {
    var t = text
    if tidy {
        let german = isGerman(t, language: language)
        t = removeStutters(removeFillers(t, german: german), german: german)
    }
    t = vocabulary.apply(t)
    t = fixTechTerms(t, extra: vocabulary.terms.map(\.text))
    t = fixCJKSpacing(t)
    return t.trimmingCharacters(in: .whitespacesAndNewlines)
}
