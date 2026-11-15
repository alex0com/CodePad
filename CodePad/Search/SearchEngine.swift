import Foundation

/// Find widget toggles, matching VS Code's find widget.
nonisolated struct SearchOptions: Equatable, Sendable {
    var matchCase = false
    var wholeWord = false
    var useRegex = false
    var preserveCase = false
}

nonisolated enum SearchError: LocalizedError, Equatable {
    case invalidPattern(String)

    var errorDescription: String? {
        switch self {
        case .invalidPattern(let message): message
        }
    }
}

/// Pure search/replace logic. All ranges are UTF-16 `NSRange`s, matching `NSString`/`UITextView`.
nonisolated enum SearchEngine {
    /// VS Code stops counting matches at this limit.
    static let matchLimit = 19_999

    /// Builds a regex for the query, or `nil` for an empty query.
    static func makeRegex(query: String, options: SearchOptions) throws -> NSRegularExpression? {
        guard !query.isEmpty else { return nil }
        var pattern = options.useRegex ? query : NSRegularExpression.escapedPattern(for: query)
        if options.wholeWord {
            // A match is whole-word if the character on each side is a non-word character, or the
            // match itself begins/ends with a non-word character (VS Code's word-separator rule).
            pattern = #"(?:(?<!\w)|(?=\W))(?:"# + pattern + #")(?:(?!\w)|(?<=\W))"#
        }
        var regexOptions: NSRegularExpression.Options = [.anchorsMatchLines]
        if !options.matchCase { regexOptions.insert(.caseInsensitive) }
        do {
            return try NSRegularExpression(pattern: pattern, options: regexOptions)
        } catch {
            throw SearchError.invalidPattern("Invalid regular expression")
        }
    }

    /// All matches in `range` (whole string by default), capped at `limit`.
    /// Empty matches (e.g. `^` or `\b`) are kept, mirroring VS Code, but never loop.
    static func findAll(
        _ regex: NSRegularExpression,
        in text: String,
        range: NSRange? = nil,
        limit: Int = matchLimit
    ) -> [NSRange] {
        let searchRange = range ?? NSRange(location: 0, length: (text as NSString).length)
        var results: [NSRange] = []
        regex.enumerateMatches(in: text, options: [.withTransparentBounds, .withoutAnchoringBounds], range: searchRange) { match, _, stop in
            guard let match else { return }
            results.append(match.range)
            if results.count >= limit { stop.pointee = true }
        }
        return results
    }

    /// The replacement text for one match.
    /// - Regex mode expands `$0`, `$&`, `$1`…`$99`, `$$`, and the escapes `\n`, `\t`, `\\`,
    ///   plus case modifiers `\u`, `\l` (next character) and `\U`, `\L` (rest of the group) like VS Code.
    /// - Preserve case adapts the replacement to the matched text's casing.
    static func replacement(
        for match: NSTextCheckingResult,
        in text: String,
        template: String,
        options: SearchOptions
    ) -> String {
        let ns = text as NSString
        var result: String
        if options.useRegex {
            result = expand(template: template) { group in
                guard group <= match.numberOfRanges - 1 else { return nil }
                let range = match.range(at: group)
                return range.location == NSNotFound ? "" : ns.substring(with: range)
            }
        } else {
            result = template
        }
        if options.preserveCase {
            result = preserveCase(of: ns.substring(with: match.range), in: result)
        }
        return result
    }

    /// Replaces every match within `range`. Returns the replaced span (in the original string's
    /// coordinates) and its new contents, so the caller can apply it as a single undoable edit.
    static func replaceAll(
        _ regex: NSRegularExpression,
        in text: String,
        range: NSRange? = nil,
        template: String,
        options: SearchOptions
    ) -> (span: NSRange, replacement: String, count: Int)? {
        let ns = text as NSString
        let searchRange = range ?? NSRange(location: 0, length: ns.length)
        let matches = regex.matches(in: text, options: [.withTransparentBounds, .withoutAnchoringBounds], range: searchRange)
        guard let first = matches.first, let last = matches.last else { return nil }

        let span = NSRange(location: first.range.location, length: NSMaxRange(last.range) - first.range.location)
        var output = ""
        var cursor = span.location
        for match in matches {
            output += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            output += replacement(for: match, in: text, template: template, options: options)
            cursor = NSMaxRange(match.range)
        }
        return (span, output, matches.count)
    }

    // MARK: Template expansion

    private enum CaseModifier { case upperNext, lowerNext, upperAll, lowerAll }

    static func expand(template: String, group: (Int) -> String?) -> String {
        var output = ""
        var modifier: CaseModifier?
        let chars = Array(template)
        var i = 0

        func appendGroup(_ value: String) {
            switch modifier {
            case .upperNext: output += value.prefix(1).uppercased() + value.dropFirst()
            case .lowerNext: output += value.prefix(1).lowercased() + value.dropFirst()
            case .upperAll: output += value.uppercased()
            case .lowerAll: output += value.lowercased()
            case nil: output += value
            }
            modifier = nil
        }

        while i < chars.count {
            let c = chars[i]
            let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
            if c == "\\", let next {
                switch next {
                case "n": output.append("\n")
                case "t": output.append("\t")
                case "\\": output.append("\\")
                case "u": modifier = .upperNext
                case "l": modifier = .lowerNext
                case "U": modifier = .upperAll
                case "L": modifier = .lowerAll
                default: output.append(c); output.append(next)
                }
                i += 2
                continue
            }
            if c == "$", let next {
                if next == "$" {
                    output.append("$")
                    i += 2
                    continue
                }
                if next == "&" {
                    appendGroup(group(0) ?? "")
                    i += 2
                    continue
                }
                if let d1 = next.wholeNumberValue {
                    // Prefer a two-digit group if it exists, as VS Code does.
                    if i + 2 < chars.count, let d2 = chars[i + 2].wholeNumberValue, let value = group(d1 * 10 + d2) {
                        appendGroup(value)
                        i += 3
                        continue
                    }
                    if let value = group(d1) {
                        appendGroup(value)
                        i += 2
                        continue
                    }
                }
            }
            output.append(c)
            i += 1
        }
        return output
    }

    // MARK: Preserve case

    /// Port of VS Code's `buildReplaceStringWithCasePreserved`.
    static func preserveCase(of matched: String, in replacement: String) -> String {
        guard !matched.isEmpty, !replacement.isEmpty else { return replacement }

        for separator in ["-", "_"] where matched.contains(separator) && replacement.contains(separator) {
            let matchParts = matched.components(separatedBy: separator)
            let replaceParts = replacement.components(separatedBy: separator)
            if matchParts.count == replaceParts.count {
                return zip(matchParts, replaceParts)
                    .map { preserveCase(of: $0, in: $1) }
                    .joined(separator: separator)
            }
        }

        if matched.uppercased() == matched, matched.lowercased() != matched {
            return replacement.uppercased()
        }
        if matched.lowercased() == matched, matched.uppercased() != matched {
            return replacement.lowercased()
        }
        guard let first = matched.first else { return replacement }
        if first.isUppercase {
            return replacement.prefix(1).uppercased() + replacement.dropFirst()
        }
        if first.isLowercase {
            return replacement.prefix(1).lowercased() + replacement.dropFirst()
        }
        return replacement
    }
}
