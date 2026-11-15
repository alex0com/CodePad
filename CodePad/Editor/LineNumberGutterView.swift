import UIKit

/// Draws line numbers for the visible part of a text view. Lives beside the text view and
/// follows its vertical scroll offset, so it stays fixed while the text scrolls horizontally.
final class LineNumberGutterView: UIView {
    weak var textView: UITextView?
    var lineIndex = LineIndex()
    var currentLine = 0
    var font = UIFont.monospacedSystemFont(ofSize: 14, weight: .regular) {
        didSet { invalidateIntrinsicContentSize() }
    }

    static let horizontalPadding: CGFloat = 10

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.gutterBackground
        isOpaque = true
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Width needed for the current number of lines (at least 3 digits, like VS Code).
    var requiredWidth: CGFloat {
        let digits = max(3, String(lineIndex.lineCount).count)
        let digitWidth = ("8" as NSString).size(withAttributes: [.font: font]).width
        return ceil(CGFloat(digits) * digitWidth + Self.horizontalPadding * 2)
    }

    override func draw(_ rect: CGRect) {
        guard let textView, let context = UIGraphicsGetCurrentContext() else { return }
        context.setFillColor(Theme.gutterBackground.cgColor)
        context.fill(bounds)

        let layoutManager = textView.layoutManager
        let container = textView.textContainer
        let inset = textView.textContainerInset
        let offsetY = textView.contentOffset.y

        let visible = CGRect(x: 0, y: offsetY - inset.top, width: container.size.width, height: textView.bounds.height)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visible, in: container)

        let normal: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Theme.gutterForeground]
        let active: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Theme.gutterActiveForeground]

        func drawNumber(_ line: Int, fragmentRect: CGRect) {
            let label = String(line + 1) as NSString
            let attributes = line == currentLine ? active : normal
            let size = label.size(withAttributes: attributes)
            let y = fragmentRect.minY + inset.top - offsetY + (fragmentRect.height - size.height) / 2
            let x = bounds.width - Self.horizontalPadding - size.width
            label.draw(at: CGPoint(x: x, y: y), withAttributes: attributes)
        }

        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { [lineIndex] fragmentRect, _, _, fragmentGlyphRange, _ in
            let charIndex = layoutManager.characterIndexForGlyph(at: fragmentGlyphRange.location)
            guard lineIndex.isLineStart(charIndex) else { return }
            drawNumber(lineIndex.line(containing: charIndex), fragmentRect: fragmentRect)
        }

        let extra = layoutManager.extraLineFragmentRect
        if !extra.isEmpty {
            drawNumber(lineIndex.lineCount - 1, fragmentRect: extra)
        }
    }
}

/// Drawn behind the text: current-line highlight, find matches and the find-in-selection range.
final class EditorDecorationView: UIView {
    weak var textView: UITextView?
    var matches: [NSRange] = []
    var currentMatch: Int?
    var findScope: NSRange?
    var highlightCurrentLine = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Keeps the view covering just the visible area (in text view coordinates).
    func follow(_ visibleRect: CGRect) {
        if frame != visibleRect { frame = visibleRect }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let textView, let context = UIGraphicsGetCurrentContext() else { return }
        let layoutManager = textView.layoutManager
        let container = textView.textContainer
        let inset = textView.textContainerInset
        let origin = CGPoint(x: inset.left - frame.minX, y: inset.top - frame.minY)

        let visibleRect = CGRect(x: frame.minX - inset.left, y: frame.minY - inset.top, width: frame.width, height: frame.height)
        let visibleGlyphs = layoutManager.glyphRange(forBoundingRect: visibleRect, in: container)
        let visibleChars = layoutManager.characterRange(forGlyphRange: visibleGlyphs, actualGlyphRange: nil)

        func fill(_ range: NSRange, color: UIColor, fullWidth: Bool = false) {
            context.setFillColor(color.cgColor)
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            if fullWidth {
                layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, _, _ in
                    context.fill(CGRect(x: 0, y: rect.minY + origin.y, width: self.bounds.width, height: rect.height))
                }
                return
            }
            layoutManager.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in
                context.fill(rect.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -0.5, dy: 0))
            }
        }

        if let scope = findScope {
            let range = NSIntersectionRange(scope, visibleChars)
            if range.length > 0 { fill(range, color: Theme.findRange) }
        }

        let selection = textView.selectedRange
        if highlightCurrentLine, selection.length == 0 {
            let length = textView.textStorage.length
            if selection.location >= length, layoutManager.extraLineFragmentRect.height > 0,
               length == 0 || (textView.textStorage.string as NSString).character(at: length - 1) == 10 {
                let rect = layoutManager.extraLineFragmentRect
                context.setFillColor(Theme.currentLine.cgColor)
                context.fill(CGRect(x: 0, y: rect.minY + origin.y, width: bounds.width, height: rect.height))
            } else if length > 0 {
                let line = (textView.textStorage.string as NSString).lineRange(for: NSRange(location: min(selection.location, length), length: 0))
                fill(line, color: Theme.currentLine, fullWidth: true)
            }
        }

        guard !matches.isEmpty else { return }
        var index = firstMatch(endingAfter: visibleChars.location)
        let end = NSMaxRange(visibleChars)
        while index < matches.count, matches[index].location <= end {
            let range = matches[index]
            if range.length > 0 {
                fill(range, color: index == currentMatch ? Theme.findMatch : Theme.findMatchHighlight)
            }
            index += 1
        }
    }

    private func firstMatch(endingAfter location: Int) -> Int {
        var low = 0, high = matches.count
        while low < high {
            let mid = (low + high) / 2
            if NSMaxRange(matches[mid]) < location { low = mid + 1 } else { high = mid }
        }
        return low
    }
}
