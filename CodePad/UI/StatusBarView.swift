import SwiftUI

/// Bottom status bar: cursor position, indentation, encoding, line endings and language.
struct StatusBarView: View {
    @Bindable var workspace: WorkspaceModel
    let document: EditorDocument
    @Bindable private var settings = EditorSettings.shared

    var body: some View {
        HStack(spacing: 14) {
            Spacer(minLength: 0)
            Button {
                workspace.isGoToLinePresented = true
            } label: {
                Text(positionText)
            }
            .accessibilityLabel("Go to Line, \(positionText)")
            .help("Go to Line/Column (⌃G)")

            Menu {
                Picker("Tab Size", selection: $settings.tabSize) {
                    ForEach([2, 4, 8], id: \.self) { Text("\($0)").tag($0) }
                }
                Toggle("Indent Using Spaces", isOn: $settings.insertSpaces)
            } label: {
                Text(settings.insertSpaces ? "Spaces: \(settings.tabSize)" : "Tab Size: \(settings.tabSize)")
            }
            .help("Select Indentation")
            .compactHidden()

            Text(document.encoding.rawValue)
                .help("File Encoding")
                .compactHidden()

            Menu {
                ForEach(LineEnding.allCases, id: \.self) { ending in
                    Button(ending.rawValue) { workspace.setLineEnding(ending) }
                }
            } label: {
                Text(document.lineEnding.rawValue)
            }
            .help("Select End of Line Sequence")

            Menu {
                Picker("Language", selection: Binding(
                    get: { document.language },
                    set: { workspace.setLanguage($0) }
                )) {
                    ForEach(Language.allCases) { Text($0.displayName).tag($0) }
                }
            } label: {
                Text(document.language.displayName)
            }
            .help("Select Language Mode")
        }
        .font(.system(size: 12))
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Color(Theme.statusBar))
    }

    private var positionText: String {
        var text = "Ln \(document.cursorLine), Col \(document.cursorColumn)"
        if document.selectedLength > 0 { text += " (\(document.selectedLength) selected)" }
        return text
    }
}

private struct CompactHidden: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        if sizeClass != .compact { content }
    }
}

extension View {
    func compactHidden() -> some View { modifier(CompactHidden()) }
}
