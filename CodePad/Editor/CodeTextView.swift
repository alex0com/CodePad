import UIKit

/// Text view configured for code: no autocorrection, monospaced text, indentation helpers.
final class CodeTextView: UITextView {
    var indentUnit = "    "
    var tabSize = 4
    var onEscape: (() -> Void)?
    /// Routes the system Find commands (⌘F, ⌥⌘F, ⌘G, ⇧⌘G) to CodePad's find widget.
    var onFindAction: ((FindAction) -> Void)?

    enum FindAction { case find, replace, next, previous }

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        self.textContainer.widthTracksTextView = true
        autocorrectionType = .no
        autocapitalizationType = .none
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        inlinePredictionType = .no
        keyboardType = .asciiCapable
        dataDetectorTypes = []
        alwaysBounceVertical = true
        showsHorizontalScrollIndicator = false
        keyboardDismissMode = .interactive
        contentInsetAdjustmentBehavior = .never
        if #available(iOS 18.0, *) {
            writingToolsBehavior = .none
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var keyCommands: [UIKeyCommand]? {
        let shiftTab = UIKeyCommand(input: "\t", modifierFlags: .shift, action: #selector(outdentSelection))
        shiftTab.wantsPriorityOverSystemBehavior = true
        let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escapePressed))
        escape.wantsPriorityOverSystemBehavior = true
        let indent = UIKeyCommand(title: "Indent Line", action: #selector(indentSelection), input: "]", modifierFlags: .command)
        let outdent = UIKeyCommand(title: "Outdent Line", action: #selector(outdentSelection), input: "[", modifierFlags: .command)
        return [shiftTab, escape, indent, outdent]
    }

    @objc private func escapePressed() {
        onEscape?()
    }

    override func find(_ sender: Any?) { onFindAction?(.find) }
    override func findAndReplace(_ sender: Any?) { onFindAction?(.replace) }
    override func findNext(_ sender: Any?) { onFindAction?(.next) }
    override func findPrevious(_ sender: Any?) { onFindAction?(.previous) }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(find(_:)), #selector(findAndReplace(_:)), #selector(findNext(_:)), #selector(findPrevious(_:)):
            onFindAction != nil
        case #selector(useSelectionForFind(_:)):
            false
        default:
            super.canPerformAction(action, withSender: sender)
        }
    }

    // MARK: Editing helpers

    private var nsText: NSString { textStorage.string as NSString }

    /// Replaces `range` with `string` through UITextInput so the change is undoable.
    func replace(_ range: NSRange, with string: String) {
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length),
              let textRange = textRange(from: start, to: end) else { return }
        replace(textRange, withText: string)
    }

    /// Handles Return (auto-indent), Tab (indent) and line-ending normalization.
    /// Returns `true` if the change was handled here and the default insertion should be skipped.
    func handleTextInput(in range: NSRange, replacement text: String) -> Bool {
        if text.contains("\r") {
            let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            replace(range, with: normalized)
            return true
        }
        if text == "\n" {
            insertNewlineWithIndent(at: range)
            return true
        }
        if text == "\t" {
            if range.length > 0, nsText.substring(with: range).contains("\n") {
                indentSelection()
            } else {
                insertTab(at: range)
            }
            return true
        }
        return false
    }

    /// Tab from on-screen buttons: same behavior as the Tab key (indent or insert spaces).
    func insertTab() {
        if !handleTextInput(in: selectedRange, replacement: "\t") {
            insertText("\t")
        }
    }

    private func insertTab(at range: NSRange) {
        if indentUnit == "\t" {
            replace(range, with: "\t")
            return
        }
        let lineStart = nsText.lineRange(for: NSRange(location: range.location, length: 0)).location
        let column = range.location - lineStart
        let spaces = tabSize - (column % tabSize)
        replace(range, with: String(repeating: " ", count: spaces))
    }

    private func insertNewlineWithIndent(at range: NSRange) {
        let text = nsText
        let line = text.lineRange(for: NSRange(location: range.location, length: 0))
        let beforeCursor = text.substring(with: NSRange(location: line.location, length: range.location - line.location))
        let indent = String(beforeCursor.prefix { $0 == " " || $0 == "\t" })

        let trimmed = beforeCursor.trimmingCharacters(in: .whitespaces)
        let opensBlock = trimmed.hasSuffix("{") || trimmed.hasSuffix("[") || trimmed.hasSuffix("(") || trimmed.hasSuffix(":")
        let afterIndex = NSMaxRange(range)
        let nextChar = afterIndex < text.length ? text.substring(with: NSRange(location: afterIndex, length: 1)) : ""
        let closesBlock = ["}", "]", ")"].contains(nextChar) && trimmed.last.map { "{[(".contains($0) } == true

        if closesBlock {
            // `{|}` → "{\n\t|\n}"
            let inner = indent + indentUnit
            replace(range, with: "\n" + inner + "\n" + indent)
            selectedRange = NSRange(location: range.location + 1 + (inner as NSString).length, length: 0)
        } else if opensBlock && (trimmed.hasSuffix(":") ? isPythonLike : true) {
            replace(range, with: "\n" + indent + indentUnit)
        } else {
            replace(range, with: "\n" + indent)
        }
    }

    /// Set by the controller; enables indenting after a trailing `:`.
    var isPythonLike = false

    @objc func indentSelection() {
        transformSelectedLines { line in line.isEmpty ? line : indentUnit + line }
    }

    @objc func outdentSelection() {
        transformSelectedLines { line in
            if line.hasPrefix("\t") { return String(line.dropFirst()) }
            let spaces = line.prefix { $0 == " " }.count
            return String(line.dropFirst(min(spaces, tabSize)))
        }
    }

    private func transformSelectedLines(_ transform: (String) -> String) {
        let text = nsText
        let selection = selectedRange
        var lines = text.lineRange(for: selection)
        // Don't include the line after a selection that ends right at a line start.
        if selection.length > 0, NSMaxRange(selection) == NSMaxRange(lines),
           NSMaxRange(selection) > 0, text.character(at: NSMaxRange(selection) - 1) == 10 {
            lines = text.lineRange(for: NSRange(location: selection.location, length: selection.length - 1))
        }
        let original = text.substring(with: lines)
        let hasTrailingNewline = original.hasSuffix("\n")
        var parts = original.components(separatedBy: "\n")
        if hasTrailingNewline { parts.removeLast() }
        let firstLineOld = parts.first ?? ""
        parts = parts.map(transform)
        var updated = parts.joined(separator: "\n")
        if hasTrailingNewline { updated += "\n" }
        guard updated != original else { return }

        replace(lines, with: updated)
        let firstDelta = ((parts.first ?? "") as NSString).length - (firstLineOld as NSString).length
        let totalDelta = (updated as NSString).length - (original as NSString).length
        if selection.length == 0 {
            selectedRange = NSRange(location: max(lines.location, selection.location + firstDelta), length: 0)
        } else {
            let start = max(lines.location, selection.location + firstDelta)
            let end = max(start, NSMaxRange(selection) + totalDelta)
            selectedRange = NSRange(location: start, length: end - start)
        }
    }
}
