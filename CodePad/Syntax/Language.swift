import Foundation

/// Languages with built-in highlighting. Detection mirrors VS Code's extension/filename associations.
nonisolated enum Language: String, CaseIterable, Identifiable, Sendable {
    case plainText
    case swift
    case javascript
    case typescript
    case python
    case json
    case html
    case xml
    case css
    case c
    case cpp
    case objectiveC
    case java
    case kotlin
    case go
    case rust
    case shell
    case yaml
    case markdown

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .plainText: "Plain Text"
        case .swift: "Swift"
        case .javascript: "JavaScript"
        case .typescript: "TypeScript"
        case .python: "Python"
        case .json: "JSON"
        case .html: "HTML"
        case .xml: "XML"
        case .css: "CSS"
        case .c: "C"
        case .cpp: "C++"
        case .objectiveC: "Objective-C"
        case .java: "Java"
        case .kotlin: "Kotlin"
        case .go: "Go"
        case .rust: "Rust"
        case .shell: "Shell Script"
        case .yaml: "YAML"
        case .markdown: "Markdown"
        }
    }

    /// SF Symbol shown in tabs and the Explorer.
    var symbolName: String {
        switch self {
        case .plainText: "doc.text"
        case .markdown: "doc.richtext"
        case .json, .yaml, .xml: "curlybraces"
        case .html: "chevron.left.forwardslash.chevron.right"
        case .css: "paintbrush"
        case .shell: "terminal"
        case .swift: "swift"
        default: "doc.plaintext"
        }
    }

    /// Line comment token, used for documentation and grammar construction.
    var lineComment: String? {
        switch self {
        case .python, .shell, .yaml: "#"
        case .plainText, .json, .html, .xml, .css, .markdown: nil
        default: "//"
        }
    }

    /// Extension used when an untitled document needs a file name (Save As, Share).
    var fileExtension: String {
        switch self {
        case .plainText: "txt"
        case .swift: "swift"
        case .javascript: "js"
        case .typescript: "ts"
        case .python: "py"
        case .json: "json"
        case .html: "html"
        case .xml: "xml"
        case .css: "css"
        case .c: "c"
        case .cpp: "cpp"
        case .objectiveC: "m"
        case .java: "java"
        case .kotlin: "kt"
        case .go: "go"
        case .rust: "rs"
        case .shell: "sh"
        case .yaml: "yaml"
        case .markdown: "md"
        }
    }

    static func detect(fileName: String) -> Language {
        let lower = fileName.lowercased()
        switch lower {
        case "makefile", "dockerfile": return .shell
        case ".bashrc", ".zshrc", ".profile", ".bash_profile", ".zprofile", ".env": return .shell
        case "podfile", "gemfile": return .plainText
        case "package.swift": return .swift
        default: break
        }
        let ext = (lower as NSString).pathExtension
        switch ext {
        case "swift": return .swift
        case "js", "mjs", "cjs", "jsx": return .javascript
        case "ts", "mts", "cts", "tsx": return .typescript
        case "py", "pyw", "pyi": return .python
        case "json", "jsonc", "json5", "webmanifest": return .json
        case "html", "htm", "xhtml", "vue", "svelte": return .html
        case "xml", "plist", "svg", "xsd", "xsl", "storyboard", "xib": return .xml
        case "css", "scss", "sass", "less": return .css
        case "c", "h": return .c
        case "cc", "cpp", "cxx", "c++", "hpp", "hh", "hxx", "ino": return .cpp
        case "m", "mm": return .objectiveC
        case "java": return .java
        case "kt", "kts": return .kotlin
        case "go": return .go
        case "rs": return .rust
        case "sh", "bash", "zsh", "fish", "command": return .shell
        case "yml", "yaml": return .yaml
        case "md", "markdown", "mdown", "mkd": return .markdown
        default: return .plainText
        }
    }
}
