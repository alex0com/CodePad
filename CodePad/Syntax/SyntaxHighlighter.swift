import UIKit

/// Applies grammar tokens to a text storage as foreground colors.
///
/// - On load, a full pass is tokenized off the main thread and applied on main.
/// - On each edit, the edited lines are re-highlighted immediately so typing looks right.
/// - A debounced full pass then fixes multi-line constructs (block comments, multi-line strings),
///   applying only the region whose tokens actually changed.
/// - Very large documents skip full passes and highlight only the visible range plus a margin.
final class SyntaxHighlighter {
    static let fullPassLimit = 1_000_000

    private let textStorage: NSTextStorage
    private(set) var language: Language
    private var grammar: Grammar?

    /// Tokens from the last full pass, in current text coordinates up to `pendingDamage`.
    private var tokens: [Token] = []
    private var tokensTextLength = 0
    /// Union of ranges edited or recolored since the last full pass (current text coordinates).
    private var pendingDamage: NSRange?
    private var version = 0
    private var fullPassTask: Task<Void, Never>?

    var isLargeDocument: Bool { textStorage.length > Self.fullPassLimit }

    init(textStorage: NSTextStorage, language: Language) {
        self.textStorage = textStorage
        self.language = language
        self.grammar = Grammars.grammar(for: language)
    }

    func setLanguage(_ language: Language) {
        self.language = language
        grammar = Grammars.grammar(for: language)
        tokens = []
        pendingDamage = nil
        resetColors(in: NSRange(location: 0, length: textStorage.length))
        highlightAll()
    }

    /// Full highlight (used on load and language change). Large documents are handled by `highlightVisible`.
    func highlightAll() {
        guard grammar != nil, !isLargeDocument else { return }
        scheduleFullPass(delay: 0)
    }

    /// Lines edited since the last flush, in current text coordinates.
    private var pendingLines: NSRange?
    private var flushScheduled = false

    /// Called from the text storage delegate after characters change. Attribute changes aren't
    /// allowed while the text storage is processing an edit, so recoloring is deferred to `flush()`,
    /// which runs before the next frame is drawn.
    func textDidChange(editedRange: NSRange, changeInLength delta: Int) {
        version += 1
        guard grammar != nil else { return }

        let ns = textStorage.string as NSString
        let lines = ns.lineRange(for: NSRange(location: min(editedRange.location, ns.length), length: min(editedRange.length, ns.length - min(editedRange.location, ns.length))))
        pendingLines = pendingLines.map { NSUnionRange(clamped(Self.shift($0, editedRange: editedRange, delta: delta)), lines) } ?? lines
        pendingDamage = pendingDamage.map { NSUnionRange(clamped(Self.shift($0, editedRange: editedRange, delta: delta)), lines) } ?? lines

        if !flushScheduled {
            flushScheduled = true
            DispatchQueue.main.async { [weak self] in self?.flush() }
        }
        if !isLargeDocument {
            scheduleFullPass(delay: 0.3)
        }
    }

    private func flush() {
        flushScheduled = false
        guard let grammar, let pending = pendingLines else { return }
        pendingLines = nil
        let ns = textStorage.string as NSString
        let lines = ns.lineRange(for: clamped(pending))
        apply(grammar.tokens(in: textStorage.string, range: lines), in: lines)
    }

    /// Maps a range from before an edit into the coordinates after it.
    nonisolated static func shift(_ range: NSRange, editedRange: NSRange, delta: Int) -> NSRange {
        var range = range
        let oldEditEnd = editedRange.location + editedRange.length - delta
        if range.location >= oldEditEnd {
            range.location += delta
        } else if NSMaxRange(range) > editedRange.location {
            range.length = max(0, range.length + delta)
        }
        return range
    }

    /// Highlights the given range (expanded to whole lines). Used for very large documents on scroll.
    func highlightVisible(_ range: NSRange) {
        guard let grammar, isLargeDocument else { return }
        let ns = textStorage.string as NSString
        let margin = 20_000
        let start = max(0, range.location - margin)
        let end = min(ns.length, NSMaxRange(range) + margin)
        let lines = ns.lineRange(for: NSRange(location: start, length: end - start))
        apply(grammar.tokens(in: textStorage.string, range: lines), in: lines)
    }

    // MARK: Full pass

    private func scheduleFullPass(delay: TimeInterval) {
        fullPassTask?.cancel()
        guard let grammar else { return }
        let snapshot = textStorage.string
        let expectedVersion = version
        fullPassTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
                if Task.isCancelled { return }
            }
            let newTokens = await Task.detached(priority: .userInitiated) {
                grammar.tokens(in: snapshot)
            }.value
            guard let self, !Task.isCancelled, self.version == expectedVersion else { return }
            self.applyFullPass(newTokens, textLength: (snapshot as NSString).length)
        }
    }

    private func applyFullPass(_ newTokens: [Token], textLength: Int) {
        defer {
            tokens = newTokens
            tokensTextLength = textLength
            pendingDamage = nil
        }
        guard !tokens.isEmpty || pendingDamage != nil else {
            apply(newTokens, in: NSRange(location: 0, length: textLength))
            return
        }
        guard let range = Self.changedRange(
            old: tokens, oldLength: tokensTextLength,
            new: newTokens, newLength: textLength,
            damage: pendingDamage
        ) else { return }

        let lower = Self.firstIndex(in: newTokens, endingAfter: range.location)
        var slice: [Token] = []
        var index = lower
        while index < newTokens.count, newTokens[index].location < NSMaxRange(range) {
            slice.append(newTokens[index])
            index += 1
        }
        apply(slice, in: range)
    }

    /// Smallest range (in new coordinates) whose coloring differs between two token lists.
    nonisolated static func changedRange(old: [Token], oldLength: Int, new: [Token], newLength: Int, damage: NSRange?) -> NSRange? {
        var prefix = 0
        while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] { prefix += 1 }

        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix {
            let o = old[old.count - 1 - suffix]
            let n = new[new.count - 1 - suffix]
            guard o.type == n.type, o.length == n.length, oldLength - o.location == newLength - n.location else { break }
            suffix += 1
        }

        let tokensDiffer = prefix < max(old.count, new.count) - suffix
        if !tokensDiffer && damage == nil { return nil }

        var lower = newLength
        var upper = 0
        if tokensDiffer {
            if prefix < new.count - suffix {
                lower = min(lower, new[prefix].location)
                upper = max(upper, new[new.count - 1 - suffix].end)
            }
            if prefix < old.count - suffix {
                lower = min(lower, old[prefix].location)
                upper = max(upper, newLength - (oldLength - old[old.count - 1 - suffix].end))
            }
        }
        if let damage {
            lower = min(lower, damage.location)
            upper = max(upper, NSMaxRange(damage))
        }
        lower = max(0, min(lower, newLength))
        upper = max(lower, min(upper, newLength))
        return NSRange(location: lower, length: upper - lower)
    }

    private static func firstIndex(in tokens: [Token], endingAfter location: Int) -> Int {
        var low = 0, high = tokens.count
        while low < high {
            let mid = (low + high) / 2
            if tokens[mid].end <= location { low = mid + 1 } else { high = mid }
        }
        return low
    }

    // MARK: Applying attributes

    private func apply(_ tokens: [Token], in range: NSRange) {
        let range = clamped(range)
        guard range.length > 0 else { return }
        textStorage.beginEditing()
        textStorage.addAttribute(.foregroundColor, value: Theme.foreground, range: range)
        for token in tokens {
            let tokenRange = NSIntersectionRange(NSRange(location: token.location, length: token.length), range)
            if tokenRange.length > 0 {
                textStorage.addAttribute(.foregroundColor, value: Theme.color(for: token.type), range: tokenRange)
            }
        }
        textStorage.endEditing()
    }

    private func resetColors(in range: NSRange) {
        let range = clamped(range)
        guard range.length > 0 else { return }
        textStorage.addAttribute(.foregroundColor, value: Theme.foreground, range: range)
    }

    private func clamped(_ range: NSRange) -> NSRange {
        let length = textStorage.length
        let location = min(max(0, range.location), length)
        return NSRange(location: location, length: min(range.length, length - location))
    }
}
