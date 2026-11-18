import UIKit

/// Maps each window to its workspace so UIKit menu commands act on the window they were sent to.
enum WorkspaceRegistry {
    private final class WeakWorkspace {
        weak var workspace: WorkspaceModel?
        init(_ workspace: WorkspaceModel) { self.workspace = workspace }
    }

    private static var workspaces: [ObjectIdentifier: WeakWorkspace] = [:]

    static func register(_ workspace: WorkspaceModel, for window: UIWindow) {
        workspaces = workspaces.filter { $0.value.workspace != nil }
        workspaces[ObjectIdentifier(window)] = WeakWorkspace(workspace)
    }

    static func workspace(for window: UIWindow) -> WorkspaceModel? {
        workspaces[ObjectIdentifier(window)]?.workspace
    }

    static var allWorkspaces: [WorkspaceModel] {
        workspaces.values.compactMap(\.workspace)
    }
}

/// File ▸ New File / Open File… are UIKit commands (see `AppDelegate.buildMenu`). The window is
/// always on the responder chain, so it handles them for whichever window is active.
extension UIWindow {
    @objc func codePadNewFile(_ sender: Any?) {
        WorkspaceRegistry.workspace(for: self)?.newFile()
    }

    @objc func codePadOpenFile(_ sender: Any?) {
        WorkspaceRegistry.workspace(for: self)?.isImporting = true
    }
}
