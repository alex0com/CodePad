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

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
    }

    func show(_ editor: EditorViewController) {
        guard editor !== current else { return }
        if let current {
            current.willMove(toParent: nil)
            current.view.removeFromSuperview()
            current.removeFromParent()
        }
        addChild(editor)
        editor.view.frame = view.bounds
        editor.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(editor.view)
        editor.didMove(toParent: self)
        current = editor
    }
}
