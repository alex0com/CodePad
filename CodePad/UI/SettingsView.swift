import SwiftUI

struct SettingsView: View {
    @Bindable private var settings = EditorSettings.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $settings.theme) {
                        ForEach(AppTheme.allCases) { Text($0.title).tag($0) }
                    }
                    Stepper(value: $settings.fontSize, in: EditorSettings.fontSizeRange, step: 1) {
                        LabeledContent("Font Size", value: "\(Int(settings.fontSize)) pt")
                    }
                    Toggle("Line Numbers", isOn: $settings.showLineNumbers)
                    Toggle("Word Wrap", isOn: $settings.wordWrap)
                }
                Section("Indentation") {
                    Picker("Tab Size", selection: $settings.tabSize) {
                        ForEach([2, 4, 8], id: \.self) { Text("\($0)").tag($0) }
                    }
                    Toggle("Insert Spaces", isOn: $settings.insertSpaces)
                }
                Section {
                    Text("func greet(_ name: String) -> String {\n    return \"Hello, \\(name)!\"\n}")
                        .font(.system(size: settings.fontSize, design: .monospaced))
                } header: {
                    Text("Preview")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
