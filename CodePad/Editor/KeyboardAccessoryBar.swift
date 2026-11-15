import UIKit

/// Editing actions offered above the on-screen keyboard: Tab, cursor movement, undo/redo,
/// find, clipboard actions and the symbols that are awkward to reach on a touch keyboard.
struct EditorKeyAction {
    let symbol: String?
    let title: String?
    let label: String
    /// Shown when hovering with a pointer.
    var tooltip: String? = nil
    let perform: (CodeTextView) -> Void

    static let symbols = ["{", "}", "(", ")", "[", "]", "<", ">", ";", "=", "\"", "'", "/", "\\", "|", "&", "$", "#", "_", "-", "+", "*", ":"]

    static let navigation: [EditorKeyAction] = {
        [
            EditorKeyAction(symbol: "arrow.right.to.line", title: nil, label: "Tab", tooltip: "Indent / Insert Tab (⇥)") { $0.insertTab() },
            EditorKeyAction(symbol: "arrow.left", title: nil, label: "Left", tooltip: "Move Cursor Left (←)") { $0.moveCursor(by: -1) },
            EditorKeyAction(symbol: "arrow.right", title: nil, label: "Right", tooltip: "Move Cursor Right (→)") { $0.moveCursor(by: 1) },
            EditorKeyAction(symbol: "arrow.uturn.backward", title: nil, label: "Undo", tooltip: "Undo (⌘Z)") { $0.undoManager?.undo() },
            EditorKeyAction(symbol: "arrow.uturn.forward", title: nil, label: "Redo", tooltip: "Redo (⇧⌘Z)") { $0.undoManager?.redo() },
        ]
    }()

    static func editing(onFind: @escaping () -> Void) -> [EditorKeyAction] {
        [
            EditorKeyAction(symbol: "magnifyingglass", title: nil, label: "Find", tooltip: "Find (⌘F)") { _ in onFind() },
            EditorKeyAction(symbol: "selection.pin.in.out", title: nil, label: "Select All", tooltip: "Select All (⌘A)") { $0.selectAll(nil) },
            EditorKeyAction(symbol: "doc.on.doc", title: nil, label: "Copy", tooltip: "Copy (⌘C)") { $0.copy(nil) },
            EditorKeyAction(symbol: "doc.on.clipboard", title: nil, label: "Paste", tooltip: "Paste (⌘V)") { $0.paste(nil) },
        ]
    }
}

/// iPhone: a scrolling row of actions and symbols attached above the keyboard.
final class KeyboardAccessoryBar: UIInputView {
    weak var textView: CodeTextView?

    private let scrollView = UIScrollView()
    private let stack = UIStackView()

    init(onFind: @escaping () -> Void) {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 44), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        translatesAutoresizingMaskIntoConstraints = false

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 44),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 5),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -5),
            stack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor, constant: -10),
        ])

        for action in EditorKeyAction.navigation + EditorKeyAction.editing(onFind: onFind) {
            addButton(action)
        }
        for symbol in EditorKeyAction.symbols {
            addButton(EditorKeyAction(symbol: nil, title: symbol, label: symbol) { $0.insertText(symbol) })
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func addButton(_ action: EditorKeyAction) {
        var configuration = UIButton.Configuration.gray()
        configuration.cornerStyle = .medium
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
        if let symbol = action.symbol {
            configuration.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium))
        }
        if let title = action.title {
            var attributed = AttributedString(title)
            attributed.font = .monospacedSystemFont(ofSize: 17, weight: .medium)
            configuration.attributedTitle = attributed
        }
        let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            guard let textView = self?.textView else { return }
            UIDevice.current.playInputClick()
            action.perform(textView)
        })
        button.accessibilityLabel = action.label
        button.toolTip = action.tooltip ?? action.label
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true
        stack.addArrangedSubview(button)
    }
}

extension KeyboardAccessoryBar: UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}

extension CodeTextView {
    /// iPad: places the actions in the keyboard's shortcuts bar, which iPadOS also shows
    /// (collapsed) when a hardware keyboard is attached.
    func installShortcutsBar(onFind: @escaping () -> Void) {
        // Buttons as custom views so each one shows a tooltip when hovered with a pointer.
        func button(image: String, label: String, tooltip: String) -> UIButton {
            var configuration = UIButton.Configuration.plain()
            configuration.image = UIImage(systemName: image, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular))
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
            let button = UIButton(configuration: configuration)
            button.accessibilityLabel = label
            button.toolTip = tooltip
            button.pointerStyleProvider = { button, effect, _ in UIPointerStyle(effect: .highlight(effect.preview)) }
            return button
        }
        func item(_ action: EditorKeyAction) -> UIBarButtonItem {
            let view = button(image: action.symbol ?? "questionmark", label: action.label, tooltip: action.tooltip ?? action.label)
            view.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                action.perform(self)
            }, for: .primaryActionTriggered)
            return UIBarButtonItem(customView: view)
        }

        let symbolsButton = button(image: "curlybraces", label: "Symbols", tooltip: "Insert Symbol")
        symbolsButton.menu = UIMenu(title: "Insert Symbol", children: EditorKeyAction.symbols.map { symbol in
            UIAction(title: symbol) { [weak self] _ in self?.insertText(symbol) }
        })
        symbolsButton.showsMenuAsPrimaryAction = true

        let navigation = EditorKeyAction.navigation.map(item)
        let editing = EditorKeyAction.editing(onFind: onFind).map(item)
        inputAssistantItem.leadingBarButtonGroups = [
            UIBarButtonItemGroup(barButtonItems: navigation, representativeItem: nil),
        ]
        inputAssistantItem.trailingBarButtonGroups = [
            UIBarButtonItemGroup(barButtonItems: [UIBarButtonItem(customView: symbolsButton)] + editing, representativeItem: nil),
        ]
    }

    func moveCursor(by offset: Int) {
        let selection = selectedRange
        let base = offset < 0 ? selection.location : NSMaxRange(selection)
        let location = min(max(0, base + (selection.length > 0 ? 0 : offset)), textStorage.length)
        selectedRange = NSRange(location: location, length: 0)
    }
}
