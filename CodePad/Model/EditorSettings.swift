import UIKit

enum AppTheme: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Editor preferences, persisted in `UserDefaults` and shared by every window.
@Observable
final class EditorSettings {
    static let shared = EditorSettings()
    static let fontSizeRange: ClosedRange<Double> = 10...28
    static let defaultFontSize: Double = 14

    private let defaults: UserDefaults

    var fontSize: Double { didSet { save(fontSize, "fontSize") } }
    var theme: AppTheme { didSet { save(theme.rawValue, "theme") } }
    var wordWrap: Bool { didSet { save(wordWrap, "wordWrap") } }
    var tabSize: Int { didSet { save(tabSize, "tabSize") } }
    var insertSpaces: Bool { didSet { save(insertSpaces, "insertSpaces") } }
    var showLineNumbers: Bool { didSet { save(showLineNumbers, "showLineNumbers") } }

    /// Bumped whenever an editor-affecting setting changes, so editors can re-apply them.
    private(set) var revision = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        fontSize = defaults.object(forKey: "fontSize") as? Double ?? Self.defaultFontSize
        theme = AppTheme(rawValue: defaults.string(forKey: "theme") ?? "") ?? .system
        wordWrap = defaults.object(forKey: "wordWrap") as? Bool ?? false
        tabSize = defaults.object(forKey: "tabSize") as? Int ?? 4
        insertSpaces = defaults.object(forKey: "insertSpaces") as? Bool ?? true
        showLineNumbers = defaults.object(forKey: "showLineNumbers") as? Bool ?? true
    }

    var indentUnit: String {
        insertSpaces ? String(repeating: " ", count: tabSize) : "\t"
    }

    var font: UIFont {
        UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
    }

    func zoomIn() { fontSize = min(Self.fontSizeRange.upperBound, fontSize + 1) }
    func zoomOut() { fontSize = max(Self.fontSizeRange.lowerBound, fontSize - 1) }
    func resetZoom() { fontSize = Self.defaultFontSize }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        revision += 1
    }
}
