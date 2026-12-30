import SwiftUI

struct WorkspaceFocusedValueKey: FocusedValueKey {
    typealias Value = WorkspaceModel
}

extension FocusedValues {
    var workspace: WorkspaceModel? {
        get { self[WorkspaceFocusedValueKey.self] }
        set { self[WorkspaceFocusedValueKey.self] = newValue }
    }
}

/// Menu bar commands with VS Code-style shortcuts. They appear in the iPad ⌘-hold overlay.
struct AppCommands: Commands {
    @FocusedValue(\.workspace) private var workspace

    private var hasEditor: Bool { workspace?.activeDocument != nil }

    var body: some Commands {
        // New File (⌘N) and Open File… (⌘O) are UIKit commands added in `AppDelegate.buildMenu`.
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .saveItem) {
            Button("Save") { workspace?.saveActive() }
                .keyboardShortcut("s")
                .disabled(!hasEditor)
            Button("Save As…") { workspace?.saveAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!hasEditor)
            Button("Close Editor") { workspace?.closeActive() }
                .keyboardShortcut("w")
                .disabled(!hasEditor)
        }

        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { workspace?.isSettingsPresented = true }
                .keyboardShortcut(",")
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Find") { workspace?.showFind(replace: false) }
                .keyboardShortcut("f")
                .disabled(!hasEditor)
            Button("Replace") { workspace?.showFind(replace: true) }
                .keyboardShortcut("f", modifiers: [.command, .option])
                .disabled(!hasEditor)
            Button("Find Next") { workspace?.find.findNext() }
                .keyboardShortcut("g")
                .disabled(!hasEditor)
            Button("Find Previous") { workspace?.find.findPrevious() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(!hasEditor)
        }

        CommandMenu("Go") {
            Button("Go to Line…") { workspace?.isGoToLinePresented = true }
                .keyboardShortcut("g", modifiers: .control)
                .disabled(!hasEditor)
            Divider()
            Button("Next Editor") { workspace?.selectNextTab(offset: 1) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
                .disabled(!hasEditor)
            Button("Previous Editor") { workspace?.selectNextTab(offset: -1) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
                .disabled(!hasEditor)
        }

        CommandGroup(replacing: .sidebar) {
            Button("Toggle Files Panel") { workspace?.isSidebarVisible.toggle() }
                .keyboardShortcut("b")
                .disabled(workspace == nil)
            Button("Toggle Preview") { workspace?.togglePreview() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(workspace?.activeDocument?.canPreview != true)
            Divider()
            Button("Zoom In") { EditorSettings.shared.zoomIn() }
                .keyboardShortcut("=")
            Button("Zoom Out") { EditorSettings.shared.zoomOut() }
                .keyboardShortcut("-")
            Button("Reset Zoom") { EditorSettings.shared.resetZoom() }
                .keyboardShortcut("0")
        }
    }
}
