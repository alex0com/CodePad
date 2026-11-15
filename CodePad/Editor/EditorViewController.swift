import UIKit

/// Hosts the text view, line-number gutter, decorations and highlighter for one document.
/// One instance is cached per open tab so undo history, selection and scroll position survive tab switches.
final class EditorViewController: UIViewController {
    let document: EditorDocument
    let textView: CodeTextView
    private let gutter = LineNumberGutterView()
    private let decorations = EditorDecorationView()
    /// Scrolls horizontally when word wrap is off. The text view inside it is made as wide as the
    /// longest line and handles vertical scrolling itself.
    private let horizontalScroller = UIScrollView()
    private var textWidthUpdateScheduled = false
    private(set) var highlighter: SyntaxHighlighter
    private let settings = EditorSettings.shared

    private var gutterWidth: NSLayoutConstraint!
    private var appliedFont: UIFont?
    private var appliedTabSize: Int?
    private var visibleHighlightWork: DispatchWorkItem?

    /// Called after the text changes (typing, paste, replace, undo).
    var onTextChange: (() -> Void)?
    var onEscape: (() -> Void)?
    var onFindRequested: (() -> Void)?
    var onFindAction: ((CodeTextView.FindAction) -> Void)? {
        didSet { textView.onFindAction = onFindAction }
    }

    var lineIndex: LineIndex { gutter.lineIndex }

    init(document: EditorDocument) {
        self.document = document

        let layoutManager = NSLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 4
        layoutManager.addTextContainer(container)
        document.textStorage.addLayoutManager(layoutManager)

        textView = CodeTextView(frame: .zero, textContainer: container)
        highlighter = SyntaxHighlighter(textStorage: document.textStorage, language: document.language)
        super.init(nibName: nil, bundle: nil)

        layoutManager.delegate = self
        gutter.lineIndex = LineIndex(text: document.textStorage.string as NSString)
        document.lineCount = gutter.lineIndex.lineCount
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        textView.backgroundColor = Theme.background
        textView.textContainerInset = UIEdgeInsets(top: 6, left: 0, bottom: 120, right: 8)
        textView.delegate = self
        textView.accessibilityIdentifier = "editor.textView"
        textView.onEscape = { [weak self] in self?.onEscape?() }
        textView.insertSubview(decorations, at: 0)
        decorations.textView = textView

        gutter.textView = textView
        gutter.translatesAutoresizingMaskIntoConstraints = false

        installKeyboardActions()

        horizontalScroller.translatesAutoresizingMaskIntoConstraints = false
        horizontalScroller.delegate = self
        horizontalScroller.isDirectionalLockEnabled = true
        horizontalScroller.alwaysBounceVertical = false
        horizontalScroller.showsVerticalScrollIndicator = false
        horizontalScroller.contentInsetAdjustmentBehavior = .never
        horizontalScroller.backgroundColor = Theme.background
        horizontalScroller.addSubview(textView)

        view.addSubview(horizontalScroller)
        view.addSubview(gutter)
        gutterWidth = gutter.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            gutter.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            gutter.topAnchor.constraint(equalTo: view.topAnchor),
            gutter.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            gutterWidth,
            horizontalScroller.leadingAnchor.constraint(equalTo: gutter.trailingAnchor),
            horizontalScroller.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            horizontalScroller.topAnchor.constraint(equalTo: view.topAnchor),
            horizontalScroller.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        applySettings()
        document.textStorage.delegate = self
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.redrawForAppearanceChange()
        }
        highlighter.highlightAll()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutTextView()
        decorations.follow(visibleTextRect)
        gutter.setNeedsDisplay()
        // Large documents are highlighted by visible range, which is only known after layout.
        scheduleVisibleHighlight()
    }

    // MARK: Settings

    func applySettings() {
        let font = settings.font
        let tabSize = settings.tabSize
        textView.indentUnit = settings.indentUnit
        textView.tabSize = tabSize
        textView.isPythonLike = [.python, .yaml].contains(document.language)

        if appliedFont != font || appliedTabSize != tabSize {
            // Text starts with the theme color; the highlighter recolors tokens on top of it.
            // Without this, plain-text documents would draw in UIKit's default black.
            let isInitialApplication = appliedFont == nil
            appliedFont = font
            appliedTabSize = tabSize
            let style = NSMutableParagraphStyle()
            let spaceWidth = (" " as NSString).size(withAttributes: [.font: font]).width
            style.defaultTabInterval = spaceWidth * CGFloat(tabSize)
            style.tabStops = []
            style.lineHeightMultiple = 1.1

            let storage = document.textStorage
            let wasDelegate = storage.delegate
            storage.delegate = nil
            storage.beginEditing()
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: style]
            if isInitialApplication { attributes[.foregroundColor] = Theme.foreground }
            storage.addAttributes(attributes, range: NSRange(location: 0, length: storage.length))
            storage.endEditing()
            storage.delegate = wasDelegate

            textView.typingAttributes = [.font: font, .paragraphStyle: style, .foregroundColor: Theme.foreground]
            gutter.font = UIFont.monospacedDigitSystemFont(ofSize: max(9, font.pointSize - 1), weight: .regular)
        }

        view.setNeedsLayout()
        updateGutterWidth()
        gutter.setNeedsDisplay()
        decorations.setNeedsDisplay()
    }

    // MARK: Horizontal layout

    /// The part of the text view currently on screen, in text view coordinates.
    private var visibleTextRect: CGRect {
        CGRect(x: horizontalScroller.contentOffset.x, y: textView.contentOffset.y,
               width: horizontalScroller.bounds.width, height: textView.bounds.height)
    }

    /// Sizes the text view: viewport width when wrapping, otherwise wide enough for the longest line.
    private func layoutTextView() {
        let viewport = horizontalScroller.bounds.size
        guard viewport.width > 0 else { return }
        let width = settings.wordWrap ? viewport.width : max(viewport.width, unwrappedTextWidth())
        let frame = CGRect(x: 0, y: 0, width: width, height: viewport.height)
        if textView.frame != frame { textView.frame = frame }
        if horizontalScroller.contentSize != frame.size { horizontalScroller.contentSize = frame.size }
        // Keep the vertical scroll indicator at the visible right edge.
        let hiddenRight = max(0, width - horizontalScroller.contentOffset.x - viewport.width)
        textView.verticalScrollIndicatorInsets.right = hiddenRight
    }

    /// Width needed to show the longest line without wrapping. Monospaced text makes this
    /// a character count; the laid-out width covers wide glyphs and tabs that have been laid out.
    private func unwrappedTextWidth() -> CGFloat {
        let font = appliedFont ?? settings.font
        let charWidth = ("M" as NSString).size(withAttributes: [.font: font]).width
        let longest = gutter.lineIndex.longestLineLength(textLength: document.textStorage.length)
        let used = textView.layoutManager.usedRect(for: textView.textContainer).width
        let insets = textView.textContainerInset.left + textView.textContainerInset.right
            + textView.textContainer.lineFragmentPadding * 2
        return min(Self.maximumTextWidth, ceil(max(CGFloat(longest) * charWidth, used) + insets + 40))
    }

    /// Lines longer than this wrap even with word wrap off (e.g. minified files).
    private static let maximumTextWidth: CGFloat = 40_000

    private func scheduleTextWidthUpdate() {
        guard !settings.wordWrap, !textWidthUpdateScheduled else { return }
        textWidthUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            textWidthUpdateScheduled = false
            layoutTextView()
        }
    }

    /// Keeps the caret visible horizontally (the text view only scrolls itself vertically).
    private func revealCaretHorizontally() {
        guard !settings.wordWrap, let end = textView.selectedTextRange?.end else { return }
        let caret = textView.caretRect(for: end)
        guard caret.minX.isFinite else { return }
        let visible = visibleTextRect
        var x = horizontalScroller.contentOffset.x
        if caret.maxX + 24 > visible.maxX {
            x = caret.maxX + 24 - visible.width
        } else if caret.minX - 24 < visible.minX {
            x = caret.minX - 24
        }
        x = min(max(0, x), max(0, horizontalScroller.contentSize.width - visible.width))
        if x != horizontalScroller.contentOffset.x {
            horizontalScroller.setContentOffset(CGPoint(x: x, y: 0), animated: false)
        }
    }

    /// Text, gutter and decorations use dynamic colors resolved at draw time; redraw them all
    /// when switching between light and dark so nothing keeps the previous appearance.
    private func redrawForAppearanceChange() {
        textView.layoutManager.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: document.textStorage.length))
        textView.setNeedsDisplay()
        gutter.setNeedsDisplay()
        decorations.setNeedsDisplay()
    }

    func setLanguage(_ language: Language) {
        document.language = language
        textView.isPythonLike = [.python, .yaml].contains(language)
        highlighter.setLanguage(language)
    }

    private func updateGutterWidth() {
        let width = settings.showLineNumbers ? gutter.requiredWidth : 0
        if gutterWidth.constant != width {
            gutterWidth.constant = width
        }
        gutter.isHidden = !settings.showLineNumbers
    }

    // MARK: Keyboard actions

    private func installKeyboardActions() {
        let onFind = { [weak self] in self?.onFindRequested?() ?? () }
        if traitCollection.userInterfaceIdiom == .pad {
            textView.installShortcutsBar(onFind: onFind)
        } else {
            let bar = KeyboardAccessoryBar(onFind: onFind)
            bar.textView = textView
            textView.inputAccessoryView = bar
        }
    }

    // MARK: Find support

    func setFindDecorations(matches: [NSRange], current: Int?, scope: NSRange?) {
        decorations.matches = matches
        decorations.currentMatch = current
        decorations.findScope = scope
        decorations.setNeedsDisplay()
    }

    /// Selects `range` and scrolls it into view, vertically centered if it was off screen.
    func select(_ range: NSRange, center: Bool = true) {
        let range = NSIntersectionRange(range, NSRange(location: 0, length: document.textStorage.length))
        textView.selectedRange = range
        reveal(range, center: center)
    }

    func reveal(_ range: NSRange, center: Bool) {
        let layoutManager = textView.layoutManager
        layoutManager.ensureLayout(forCharacterRange: NSRange(location: 0, length: min(NSMaxRange(range) + 1, document.textStorage.length)))
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textView.textContainer)
        if range.location >= document.textStorage.length, !layoutManager.extraLineFragmentRect.isEmpty {
            rect = layoutManager.extraLineFragmentRect
        }
        rect = rect.offsetBy(dx: textView.textContainerInset.left, dy: textView.textContainerInset.top)

        let visible = visibleTextRect.inset(by: UIEdgeInsets(top: textView.adjustedContentInset.top, left: 0, bottom: textView.adjustedContentInset.bottom, right: 0))
        if visible.contains(rect) { return }

        if center || rect.minY < visible.minY || rect.maxY > visible.maxY {
            let maxY = max(0, textView.contentSize.height - textView.bounds.height + textView.adjustedContentInset.bottom)
            let y = min(max(-textView.adjustedContentInset.top, rect.midY - textView.bounds.height / 2), maxY)
            textView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
        }
        if rect.minX < visible.minX || rect.maxX > visible.maxX {
            let maxX = max(0, horizontalScroller.contentSize.width - visible.width)
            let x = min(max(0, rect.midX - visible.width / 2), maxX)
            horizontalScroller.setContentOffset(CGPoint(x: x, y: 0), animated: false)
        }
        textView.layoutIfNeeded()
        decorations.follow(visibleTextRect)
        gutter.setNeedsDisplay()
    }

    /// Replaces `range` as a single undoable edit.
    func replace(_ range: NSRange, with string: String) {
        textView.replace(range, with: string)
    }

    // MARK: Go to line

    /// Moves the cursor to a 1-based line and column, clamped to the document.
    func goTo(line: Int, column: Int = 1) {
        let index = gutter.lineIndex
        let lineNumber = min(max(1, line), index.lineCount) - 1
        let start = index.start(ofLine: lineNumber)
        let end = lineNumber + 1 < index.lineCount ? index.start(ofLine: lineNumber + 1) - 1 : document.textStorage.length
        let location = min(start + max(0, column - 1), end)
        textView.becomeFirstResponder()
        select(NSRange(location: location, length: 0), center: true)
    }

    // MARK: Status

    private func updateCursorStatus() {
        let selection = textView.selectedRange
        let index = gutter.lineIndex
        let line = index.line(containing: selection.location)
        let column = selection.location - index.start(ofLine: line) + 1
        if document.cursorLine != line + 1 { document.cursorLine = line + 1 }
        if document.cursorColumn != column { document.cursorColumn = column }
        if document.selectedLength != selection.length { document.selectedLength = selection.length }
        if gutter.currentLine != line {
            gutter.currentLine = line
            gutter.setNeedsDisplay()
        }
        decorations.setNeedsDisplay()
    }

    private func scheduleVisibleHighlight() {
        guard highlighter.isLargeDocument else { return }
        visibleHighlightWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let visible = CGRect(origin: textView.contentOffset, size: textView.bounds.size)
            let glyphs = textView.layoutManager.glyphRange(forBoundingRect: visible, in: textView.textContainer)
            let chars = textView.layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            highlighter.highlightVisible(chars)
        }
        visibleHighlightWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }
}

// MARK: - UITextViewDelegate

extension EditorViewController: UITextViewDelegate {
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        !self.textView.handleTextInput(in: range, replacement: text)
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        updateCursorStatus()
        revealCaretHorizontally()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView === horizontalScroller {
            let hiddenRight = max(0, textView.frame.width - scrollView.contentOffset.x - scrollView.bounds.width)
            textView.verticalScrollIndicatorInsets.right = hiddenRight
        }
        decorations.follow(visibleTextRect)
        gutter.setNeedsDisplay()
        scheduleVisibleHighlight()
    }
}

// MARK: - NSTextStorageDelegate

extension EditorViewController: NSTextStorageDelegate {
    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorage.EditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        gutter.lineIndex.update(text: textStorage.string as NSString, editedRange: editedRange, changeInLength: delta)
        highlighter.textDidChange(editedRange: editedRange, changeInLength: delta)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            document.isDirty = true
            document.lineCount = gutter.lineIndex.lineCount
            updateGutterWidth()
            updateCursorStatus()
            scheduleTextWidthUpdate()
            gutter.setNeedsDisplay()
            onTextChange?()
        }
    }
}

// MARK: - NSLayoutManagerDelegate

extension EditorViewController: NSLayoutManagerDelegate {
    func layoutManager(_ layoutManager: NSLayoutManager, didCompleteLayoutFor textContainer: NSTextContainer?, atEnd layoutFinishedFlag: Bool) {
        gutter.setNeedsDisplay()
        decorations.setNeedsDisplay()
    }
}
