import Foundation

/// A word Coucou writes another way: "cloud code" → "Claude Code".
struct FlowReplacement: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var from: String
    var to: String
}

/// Say the trigger, get the whole text: "ma signature" → "Belle journée,\nLouis".
struct FlowSnippet: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var trigger: String
    var text: String
}

/// What Coucou does to the words before pasting them, and the numbers of the Statistics page
/// (tests/FlowTextTests.swift). No AppKit here: it runs in the tests as it is.
enum FlowText {
    /// A dictation ready to paste, its snippets still set aside: each trigger heard became a mark
    /// (⟦1⟧) so that nothing else (replacements, dictionary, Claude's clean-up) touches the
    /// snippet's own text; `finish` puts the texts in at the very end.
    struct Prepared: Equatable, Sendable {
        var text: String
        /// Mark → the snippet's text.
        var snippets: [String: String]
    }

    /// Snippet triggers set aside first (they are said as is), then the replacements, then the words
    /// of the dictionary get their exact spelling ("supabase" → "Supabase").
    static func prepare(_ text: String, words: [String], replacements: [FlowReplacement], snippets: [FlowSnippet]) -> Prepared {
        var out = text
        var marks: [String: String] = [:]
        for (index, snippet) in snippets.enumerated() where !snippet.text.isEmpty {
            let mark = "⟦\(index + 1)⟧"
            let replaced = replacing(snippet.trigger, with: mark, in: out)
            if replaced != out {
                marks[mark] = snippet.text
                out = replaced
            }
        }
        for replacement in replacements where !replacement.to.isEmpty {
            out = replacing(replacement.from, with: replacement.to, in: out)
        }
        for word in words where isPlainWord(word) {
            out = replacing(word, with: word, in: out)
        }
        return Prepared(text: out, snippets: marks)
    }

    /// The marks replaced by their snippets' text.
    static func finish(_ text: String, snippets: [String: String]) -> String {
        snippets.reduce(text) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
    }

    /// Whether a rewritten text still has every mark (otherwise the rewrite is not used).
    static func keepsMarks(_ text: String, _ snippets: [String: String]) -> Bool {
        snippets.keys.allSatisfy { text.contains($0) }
    }

    /// Everything done on the Mac: snippets, replacements and the dictionary.
    static func apply(_ text: String, words: [String], replacements: [FlowReplacement], snippets: [FlowSnippet]) -> String {
        let prepared = prepare(text, words: words, replacements: replacements, snippets: snippets)
        return finish(prepared.text, snippets: prepared.snippets)
    }

    /// Every occurrence of `phrase`, ignoring case and what separates its words
    /// ("rendez vous", "Rendez-vous"), but only as whole words: "art" never matches in "partir".
    static func replacing(_ phrase: String, with replacement: String, in text: String) -> String {
        guard let regex = pattern(for: phrase) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range,
                                              withTemplate: NSRegularExpression.escapedTemplate(for: replacement))
    }

    /// Whether `phrase` appears in `text` as whole words.
    static func contains(_ phrase: String, in text: String) -> Bool {
        guard let regex = pattern(for: phrase) else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func pattern(for phrase: String) -> NSRegularExpression? {
        let parts = tokens(phrase)
        guard !parts.isEmpty else { return nil }
        let body = parts.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "[^\\p{L}\\p{N}]+")
        return try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])" + body + "(?![\\p{L}\\p{N}])",
                                        options: [.caseInsensitive])
    }

    /// Only words made of letters, digits, spaces, hyphens and apostrophes get their spelling fixed:
    /// "C++" would match every lone "c".
    static func isPlainWord(_ word: String) -> Bool {
        let letters = word.filter { $0.isLetter || $0.isNumber }.count
        return letters >= 2 && word.allSatisfy { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == "'" || $0 == "’" }
    }

    /// The letters-and-digits runs of a phrase: "Rendez-vous !" → ["Rendez", "vous"].
    static func tokens(_ s: String) -> [String] {
        var out: [String] = []
        var current = ""
        for ch in s {
            if ch.isLetter || ch.isNumber { current.append(ch) }
            else if !current.isEmpty { out.append(current); current = "" }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    /// Words as you would count them: "c'est" is one word, a lone "?" none.
    static func wordCount(_ s: String) -> Int {
        s.split(whereSeparator: \.isWhitespace).filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }.count
    }

    // MARK: - Numbers

    /// Typing speed used to tell how much time dictating saved.
    static let typingWordsPerMinute = 45.0

    static func wordsPerMinute(words: Int, seconds: Double) -> Int {
        guard seconds >= 1, words > 0 else { return 0 }
        return Int((Double(words) / (seconds / 60)).rounded())
    }

    /// Minutes saved: what typing the words would have taken, less the time spent speaking them.
    static func minutesSaved(words: Int, seconds: Double) -> Double {
        max(0, Double(words) / typingWordsPerMinute - seconds / 60)
    }

    /// Days in a row with at least one dictation, ending today (or yesterday, if today has none yet).
    static func streak(days: Set<String>, today: Date, calendar: Calendar = .current) -> Int {
        var day = calendar.startOfDay(for: today)
        if !days.contains(dayKey(day, calendar: calendar)) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while days.contains(dayKey(day, calendar: calendar)) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    /// "2026-10-14", in the user's time zone.
    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 36 800 → "36,8 k" in French, "36.8K" in English: short numbers for the stat cards.
    static func shortCount(_ n: Int, locale: Locale = .current) -> String {
        guard n >= 10_000 else { return n.formatted(.number.locale(locale)) }
        let thousands = Double(n) / 1000
        let rounded = thousands >= 100 ? thousands.rounded() : (thousands * 10).rounded() / 10
        return rounded.formatted(.number.precision(.fractionLength(0...1)).locale(locale)) + " k"
    }

    static func cleanFormat(
        _ raw: String,
        style: String = "clean",
        language: String = "en",
        hudSnippets: String = "",
        appendSpace: Bool = false
    ) -> String {
        var text = raw
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        if style == "verbatim" {
            return appendSpace ? text + " " : text
        }

        let isEnglish = language.isEmpty || language == "auto" || language.lowercased().hasPrefix("en")
        if isEnglish {
            text = text.replacingOccurrences(
                of: "\\b(?:um+|uh+|erm|ah)\\b[,\\s]*",
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
            text = text.replacingOccurrences(
                of: "\\b(?:you know|i mean)\\b[,\\s]*",
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
            text = applySpokenPunctuation(text)
            text = applyScratchThat(text)
            text = cleanSpacing(text)
        }

        if !hudSnippets.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text = applyHudSnippets(text, rawSnippets: hudSnippets)
        }

        text = sentenceCase(text)
        if !text.isEmpty && !hasTerminalPunctuation(text) {
            text = addTerminalPunctuation(text)
        }
        if appendSpace && !text.isEmpty && !text.hasSuffix("\n") {
            text += " "
        }
        return text
    }

    private static func applyScratchThat(_ input: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: "\\b(?:scratch that|delete that|erase that|cancel that)\\b",
            options: [.caseInsensitive]
        ) else { return input }
        var next = input
        for _ in 0..<8 {
            let ns = next as NSString
            guard let m = regex.firstMatch(in: next, range: NSRange(location: 0, length: ns.length)) else { break }
            let before = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespaces)
            let after = ns.substring(from: m.range.location + m.range.length).trimmingCharacters(in: .whitespaces)
            let lastDot = [before.lastIndex(of: "."), before.lastIndex(of: "?"), before.lastIndex(of: "!"), before.lastIndex(of: "\n")]
                .compactMap { $0 }
                .max()
            let kept = lastDot.map { String(before[...$0]).trimmingCharacters(in: .whitespaces) } ?? ""
            next = [kept, after].filter { !$0.isEmpty }.joined(separator: " ")
        }
        return next
    }

    private static func applySpokenPunctuation(_ input: String) -> String {
        let mark = "[,.;:!?]?"
        let rules: [(String, String)] = [
            ("\\b(?:new paragraph|next paragraph|new para)\\b\(mark)", "\n\n"),
            ("\\b(?:new line|next line|line break)\\b\(mark)", "\n"),
            ("(?:^|\\n|[.!?]\\s+)\\b(?:bullet point|next bullet)\\b\(mark)\\s*", "\n- "),
            ("[ \\t]*\(mark)[ \\t]*\\bquestion mark\\b\(mark)", "?"),
            ("[ \\t]*\(mark)[ \\t]*\\b(?:exclamation point|exclamation mark)\\b\(mark)", "!"),
            ("[ \\t]*\(mark)[ \\t]*\\b(?:full stop|period)\\b\(mark)", "."),
            ("[ \\t]*\(mark)[ \\t]*\\bcomma\\b\(mark)", ","),
            ("[ \\t]*\(mark)[ \\t]*\\bcolon\\b\(mark)", ":"),
            ("[ \\t]*\(mark)[ \\t]*\\bsemicolon\\b\(mark)", ";"),
            ("\\b(?:open quote|start quote)\\b", "\""),
            ("\\b(?:close quote|end quote)\\b", "\""),
            ("\\b(?:open parenthesis|open paren)\\b", "("),
            ("\\b(?:close parenthesis|close paren)\\b", ")")
        ]
        var out = input
        for (pat, rep) in rules {
            out = out.replacingOccurrences(of: pat, with: rep, options: [.regularExpression, .caseInsensitive])
        }
        return out
    }

    private static func cleanSpacing(_ input: String) -> String {
        var out = input
        let rules: [(String, String)] = [
            ("[ \\t]+", " "),
            ("[ \\t]*\\n[ \\t]*", "\n"),
            ("\\n{3,}", "\n\n"),
            ("[ \\t]+([,.!?;:%)\\]])", "$1"),
            ("([(\\[])\\s+", "$1"),
            ("([,.!?;:])([^\\s\\n\")\\],.!?;:])", "$1 $2"),
            ("[ \\t]{2,}", " ")
        ]
        for (pat, rep) in rules {
            out = out.replacingOccurrences(of: pat, with: rep, options: .regularExpression)
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func sentenceCase(_ input: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "(^|[.!?]\\s+|\\n+)([\"'(\\[\\s]*)([a-z])") else {
            return input
        }
        let mStr = NSMutableString(string: input)
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: mStr.length)).reversed()
        for m in matches where m.numberOfRanges >= 4 {
            let letterRange = m.range(at: 3)
            let upper = mStr.substring(with: letterRange).uppercased()
            mStr.replaceCharacters(in: letterRange, with: upper)
        }
        return mStr as String
    }

    private static func hasTerminalPunctuation(_ text: String) -> Bool {
        text.range(of: "[.!?][)\"'\\]]*$", options: .regularExpression) != nil
    }

    private static func addTerminalPunctuation(_ text: String) -> String {
        if let m = text.range(of: "([)\"'\\]]+)$", options: .regularExpression) {
            let prefix = text[..<m.lowerBound]
            let closers = text[m]
            return "\(prefix).\(closers)"
        }
        return "\(text)."
    }

    private static func applyHudSnippets(_ input: String, rawSnippets: String) -> String {
        var out = input
        let lines = rawSnippets.components(separatedBy: .newlines)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            for sep in ["=>", "->", "="] {
                if let r = trimmed.range(of: sep) {
                    let trigger = String(trimmed[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let expansion = String(trimmed[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if !trigger.isEmpty && !expansion.isEmpty {
                        out = replacing(trigger, with: expansion, in: out)
                    }
                    break
                }
            }
        }
        return out
    }
}
