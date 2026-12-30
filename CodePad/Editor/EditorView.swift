import SwiftUI

/// Shows the cached editor controller of the active document.
struct EditorView: UIViewControllerRepresentable {
    let workspace: WorkspaceModel
    let document: EditorDocument

    func makeUIViewController(context: Context) -> EditorContainerViewController {
        EditorContainerViewController()
    }

    func updateUIViewController(_ container: EditorContainerViewController, context: Context) {
        container.show(workspace.editor(for: document))
    }
}

/// Swaps child editor controllers without recreating them.
final class EditorContainerViewController: UIViewController {
    private weak var current: EditorViewController?
    private var pending: EditorViewController?
    private var isSwapScheduled = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
    }

    func show(_ editor: EditorViewController) {
        pending = editor
        guard !isSwapScheduled else { return }
        if current?.textView.isFirstResponder == true {
            // Moving the keyboard to another editor makes UIKit call back into SwiftUI's keyboard
            // tracking. Doing that inside SwiftUI's view update (where this is called) makes its
            // graph cycle and the app hangs, so swap right after the update instead.
            isSwapScheduled = true
            DispatchQueue.main.async { [weak self] in self?.showPending() }
        } else {
            showPending()
        }
    }

    private func showPending() {
        isSwapScheduled = false
        guard let editor = pending else { return }
        pending = nil
        guard editor !== current else { return }
        let wasEditing = current?.textView.isFirstResponder ?? false
        addChild(editor)
        editor.view.frame = view.bounds
        editor.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(editor.view)
        editor.didMove(toParent: self)
        // Hand the keyboard over before removing the old editor, so it stays up instead of hiding.
        if wasEditing { editor.textView.becomeFirstResponder() }
        if let current {
            current.willMove(toParent: nil)
            current.view.removeFromSuperview()
            current.removeFromParent()
        }
        current = editor
    }
}
