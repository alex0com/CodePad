import UIKit

/// Token categories produced by the grammars.
nonisolated enum TokenType: UInt8, Sendable {
    case comment
    case string
    case number
    case keyword
    case control
    case type
    case function
    case variable
    case tag
    case attribute
    case heading
    case markup
}

/// VS Code Dark+ / Light+ inspired colors. All colors are dynamic and resolve against the current trait collection.
enum Theme {
    static let background = UIColor(light: 0xFFFFFF, dark: 0x1E1E1E)
    static let foreground = UIColor(light: 0x000000, dark: 0xD4D4D4)
    static let gutterBackground = UIColor(light: 0xFFFFFF, dark: 0x1E1E1E)
    static let gutterForeground = UIColor(light: 0x237893, dark: 0x858585)
    static let gutterActiveForeground = UIColor(light: 0x0B216F, dark: 0xC6C6C6)
    static let currentLine = UIColor(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.04, darkAlpha: 0.05)
    static let findMatch = UIColor(light: 0xA8AC94, dark: 0x515C6A)
    static let findMatchHighlight = UIColor(light: 0xEA5C00, dark: 0xEA5C00, lightAlpha: 0.33, darkAlpha: 0.33)
    static let findRange = UIColor(light: 0xB4B4B4, dark: 0x3A3D41, lightAlpha: 0.3, darkAlpha: 0.4)
    static let tabBarBackground = UIColor(light: 0xF3F3F3, dark: 0x252526)
    static let inactiveTab = UIColor(light: 0xECECEC, dark: 0x2D2D2D)
    static let activeTab = UIColor(light: 0xFFFFFF, dark: 0x1E1E1E)
    static let statusBar = UIColor(light: 0x007ACC, dark: 0x007ACC)
    static let widgetBackground = UIColor(light: 0xF3F3F3, dark: 0x252526)
    static let sidebarBackground = UIColor(light: 0xF3F3F3, dark: 0x252526)

    static func color(for token: TokenType) -> UIColor {
        switch token {
        case .comment: comment
        case .string: string
        case .number: number
        case .keyword: keyword
        case .control: control
        case .type: type
        case .function: function
        case .variable: variable
        case .tag: tag
        case .attribute: attribute
        case .heading: heading
        case .markup: markup
        }
    }

    private static let comment = UIColor(light: 0x008000, dark: 0x6A9955)
    private static let string = UIColor(light: 0xA31515, dark: 0xCE9178)
    private static let number = UIColor(light: 0x098658, dark: 0xB5CEA8)
    private static let keyword = UIColor(light: 0x0000FF, dark: 0x569CD6)
    private static let control = UIColor(light: 0xAF00DB, dark: 0xC586C0)
    private static let type = UIColor(light: 0x267F99, dark: 0x4EC9B0)
    private static let function = UIColor(light: 0x795E26, dark: 0xDCDCAA)
    private static let variable = UIColor(light: 0x001080, dark: 0x9CDCFE)
    private static let tag = UIColor(light: 0x800000, dark: 0x569CD6)
    private static let attribute = UIColor(light: 0xE50000, dark: 0x9CDCFE)
    private static let heading = UIColor(light: 0x800000, dark: 0x569CD6)
    private static let markup = UIColor(light: 0x0451A5, dark: 0xCE9178)
}

extension UIColor {
    convenience init(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) {
        self.init { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: dark, alpha: darkAlpha)
                : UIColor(hex: light, alpha: lightAlpha)
        }
    }

    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}
