import UIKit

/// One open editor tab. The text lives in `textStorage`, which the tab's text view edits directly.
@Observable
final class EditorDocument: Identifiable {
    let id: UUID
    var url: URL?
    private(set) var untitledName: String?
    var language: Language
    var encoding: TextEncoding
    var lineEnding: LineEnding
    var isDirty = false
    /// Shows the rendered page instead of the editor (HTML and Markdown only).
    var isPreviewing = false

    /// Cursor state reported to the status bar.
    var cursorLine = 1
    var cursorColumn = 1
    var selectedLength = 0
    var lineCount = 1

    @ObservationIgnored let textStorage: NSTextStorage

    var displayName: String { url?.lastPathComponent ?? untitledName ?? "Untitled" }
    var isUntitled: Bool { url == nil }
    var text: String { textStorage.string }
    var canPreview: Bool { language == .html || language == .markdown }

    init(untitledName: String) {
        id = UUID()
        self.untitledName = untitledName
        language = .plainText
        encoding = .utf8
        lineEnding = .lf
        textStorage = NSTextStorage()
    }

    init(url: URL, decoded: DecodedText) {
        id = UUID()
        self.url = url
        language = Language.detect(fileName: url.lastPathComponent)
        encoding = decoded.encoding
        lineEnding = decoded.lineEnding
        textStorage = NSTextStorage(string: decoded.text)
    }

    /// A new unsaved document with content shared from another app.
    init(untitledName: String, decoded: DecodedText) {
        id = UUID()
        self.untitledName = untitledName
        language = Language.detect(fileName: untitledName)
        encoding = decoded.encoding
        lineEnding = decoded.lineEnding
        textStorage = NSTextStorage(string: decoded.text)
        isDirty = true
    }

    /// Reopens an untitled document saved by `DraftStore`.
    init(draft: Draft, text: String) {
        id = draft.id
        untitledName = draft.name
        language = draft.language
        encoding = .utf8
        lineEnding = draft.lineEnding
        textStorage = NSTextStorage(string: text)
        isDirty = true
    }

    func save() throws {
        guard let url else { return }
        try TextFileIO.write(text, to: url, encoding: encoding, lineEnding: lineEnding)
        isDirty = false
    }

    /// Called after Save As moves the document to a new location.
    func didSave(to url: URL) {
        self.url = url
        untitledName = nil
        isDirty = false
        if language == .plainText {
            language = Language.detect(fileName: url.lastPathComponent)
        }
    }

    func matches(_ other: URL) -> Bool {
        url?.standardizedFileURL.resolvingSymlinksInPath() == other.standardizedFileURL.resolvingSymlinksInPath()
    }
}
