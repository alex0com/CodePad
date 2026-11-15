import SwiftUI

@main
struct CodePadApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .commands {
            AppCommands()
        }
    }
}

final class AppDelegate: UIResponder, UIApplicationDelegate {
    /// iPadOS adds a document-style File ▸ Open… (⌘O) and Open Recent that nothing in CodePad handles,
    /// so they were always disabled, and their ⌘O made the system drop SwiftUI's New/Open commands.
    /// Replace them with CodePad's own New File (⌘N) and Open File… (⌘O).
    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .main else { return }
        builder.remove(menu: .open)

        let newFile = UIKeyCommand(title: "New File", action: #selector(UIWindow.codePadNewFile(_:)), input: "n", modifierFlags: .command)
        let openFile = UIKeyCommand(title: "Open File…", action: #selector(UIWindow.codePadOpenFile(_:)), input: "o", modifierFlags: .command)
        if #available(iOS 26.0, *), builder.menu(for: .newItem) != nil {
            builder.replaceChildren(ofMenu: .newItem) { _ in [newFile, openFile] }
        } else {
            builder.insertChild(UIMenu(options: .displayInline, children: [newFile, openFile]), atStartOfMenu: .file)
        }

    }

}
