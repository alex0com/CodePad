import XCTest
@testable import CodePad

final class TextFileIOTests: XCTestCase {
    func testUTF8() throws {
        let decoded = try TextFileIO.decode(Data("héllo\nworld".utf8))
        XCTAssertEqual(decoded, DecodedText(text: "héllo\nworld", encoding: .utf8, lineEnding: .lf))
    }

    func testCRLFRoundTrip() throws {
        let original = Data("a\r\nb\r\n".utf8)
        let decoded = try TextFileIO.decode(original)
        XCTAssertEqual(decoded.text, "a\nb\n")
        XCTAssertEqual(decoded.lineEnding, .crlf)
        XCTAssertEqual(try TextFileIO.encode(decoded.text, encoding: decoded.encoding, lineEnding: decoded.lineEnding), original)
    }

    func testBOMRoundTrip() throws {
        let original = Data([0xEF, 0xBB, 0xBF]) + Data("x".utf8)
        let decoded = try TextFileIO.decode(original)
        XCTAssertEqual(decoded.encoding, .utf8BOM)
        XCTAssertEqual(decoded.text, "x")
        XCTAssertEqual(try TextFileIO.encode(decoded.text, encoding: .utf8BOM, lineEnding: .lf), original)
    }

    func testUTF16LE() throws {
        let original = Data([0xFF, 0xFE]) + "hi".data(using: .utf16LittleEndian)!
        let decoded = try TextFileIO.decode(original)
        XCTAssertEqual(decoded.encoding, .utf16LE)
        XCTAssertEqual(decoded.text, "hi")
        XCTAssertEqual(try TextFileIO.encode("hi", encoding: .utf16LE, lineEnding: .lf), original)
    }

    func testLatin1Fallback() throws {
        let decoded = try TextFileIO.decode(Data([0x63, 0x61, 0x66, 0xE9]))
        XCTAssertEqual(decoded.encoding, .latin1)
        XCTAssertEqual(decoded.text, "café")
    }

    func testBinaryIsRejected() {
        XCTAssertThrowsError(try TextFileIO.decode(Data([0x50, 0x4B, 0x00, 0x01])))
    }

    func testFileRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
        defer { try? FileManager.default.removeItem(at: url) }
        try TextFileIO.write("one\ntwo", to: url, encoding: .utf8, lineEnding: .crlf)
        XCTAssertEqual(try Data(contentsOf: url), Data("one\r\ntwo".utf8))
        XCTAssertEqual(try TextFileIO.read(url), DecodedText(text: "one\ntwo", encoding: .utf8, lineEnding: .crlf))
    }
}

final class LanguageTests: XCTestCase {
    func testDetection() {
        XCTAssertEqual(Language.detect(fileName: "main.swift"), .swift)
        XCTAssertEqual(Language.detect(fileName: "App.TSX"), .typescript)
        XCTAssertEqual(Language.detect(fileName: "index.js"), .javascript)
        XCTAssertEqual(Language.detect(fileName: "script.py"), .python)
        XCTAssertEqual(Language.detect(fileName: "package.json"), .json)
        XCTAssertEqual(Language.detect(fileName: "README.md"), .markdown)
        XCTAssertEqual(Language.detect(fileName: "Makefile"), .shell)
        XCTAssertEqual(Language.detect(fileName: "config.yml"), .yaml)
        XCTAssertEqual(Language.detect(fileName: "lib.rs"), .rust)
        XCTAssertEqual(Language.detect(fileName: "notes"), .plainText)
    }

    func testEveryGrammarCompiles() {
        for language in Language.allCases {
            if language == .plainText {
                XCTAssertNil(Grammars.grammar(for: language))
            } else {
                XCTAssertNotNil(Grammars.grammar(for: language), "\(language)")
            }
        }
    }
}

final class GrammarTests: XCTestCase {
    private func tokens(_ language: Language, _ text: String) -> [(String, TokenType)] {
        let ns = text as NSString
        return Grammars.grammar(for: language)!.tokens(in: text).map { (ns.substring(with: NSRange(location: $0.location, length: $0.length)), $0.type) }
    }

    private func type(of fragment: String, in result: [(String, TokenType)]) -> TokenType? {
        result.first { $0.0 == fragment }?.1
    }

    func testSwift() {
        let result = tokens(.swift, "func greet() -> String { return \"hi // not a comment\" } // done")
        XCTAssertEqual(type(of: "func", in: result), .keyword)
        XCTAssertEqual(type(of: "greet", in: result), .function)
        XCTAssertEqual(type(of: "String", in: result), .type)
        XCTAssertEqual(type(of: "return", in: result), .control)
        XCTAssertEqual(type(of: "\"hi // not a comment\"", in: result), .string)
        XCTAssertEqual(type(of: "// done", in: result), .comment)
    }

    func testBlockCommentSpansLines() {
        let result = tokens(.javascript, "a /* one\ntwo */ b")
        XCTAssertEqual(type(of: "/* one\ntwo */", in: result), .comment)
    }

    func testUnterminatedBlockCommentRunsToEnd() {
        let result = tokens(.c, "x /* open\nint y = 1;")
        XCTAssertEqual(type(of: "/* open\nint y = 1;", in: result), .comment)
    }

    func testJSON() {
        let result = tokens(.json, #"{"name": "CodePad", "count": 3, "ok": true}"#)
        XCTAssertEqual(type(of: #""name""#, in: result), .variable)
        XCTAssertEqual(type(of: #""CodePad""#, in: result), .string)
        XCTAssertEqual(type(of: "3", in: result), .number)
        XCTAssertEqual(type(of: "true", in: result), .keyword)
    }

    func testPython() {
        let result = tokens(.python, "def f(x):\n    # note\n    return f'{x}'")
        XCTAssertEqual(type(of: "def", in: result), .keyword)
        XCTAssertEqual(type(of: "# note", in: result), .comment)
        XCTAssertEqual(type(of: "f'{x}'", in: result), .string)
    }

    func testMarkdownHeading() {
        let result = tokens(.markdown, "# Title\ntext `code`")
        XCTAssertEqual(type(of: "# Title", in: result), .heading)
        XCTAssertEqual(type(of: "`code`", in: result), .string)
    }

    func testChangedRangeOnlyCoversDifferences() {
        let old = [Token(location: 0, length: 4, type: .keyword), Token(location: 10, length: 3, type: .string), Token(location: 20, length: 2, type: .number)]
        // Insert 2 characters at 8, turning the string token into a comment.
        let new = [Token(location: 0, length: 4, type: .keyword), Token(location: 12, length: 3, type: .comment), Token(location: 22, length: 2, type: .number)]
        let range = SyntaxHighlighter.changedRange(old: old, oldLength: 30, new: new, newLength: 32, damage: NSRange(location: 8, length: 2))
        XCTAssertEqual(range, NSRange(location: 8, length: 7))
    }
}

final class LineIndexTests: XCTestCase {
    func testBuild() {
        let index = LineIndex(text: "a\nbb\n\nc")
        XCTAssertEqual(index.lineStarts, [0, 2, 5, 6])
        XCTAssertEqual(index.line(containing: 0), 0)
        XCTAssertEqual(index.line(containing: 3), 1)
        XCTAssertEqual(index.line(containing: 6), 3)
        XCTAssertTrue(index.isLineStart(5))
        XCTAssertFalse(index.isLineStart(3))
    }

    func testIncrementalUpdatesMatchRebuild() {
        var text = "one\ntwo\nthree\nfour" as String
        var index = LineIndex(text: text as NSString)
        let edits: [(NSRange, String)] = [
            (NSRange(location: 3, length: 0), "\nnew"),      // insert a line
            (NSRange(location: 0, length: 8), ""),           // delete across lines
            (NSRange(location: 2, length: 3), "x\ny\nz"),    // replace with newlines
            (NSRange(location: 0, length: 0), "\n\n"),       // insert at start
        ]
        for (range, replacement) in edits {
            text = (text as NSString).replacingCharacters(in: range, with: replacement)
            let newLength = (replacement as NSString).length
            index.update(text: text as NSString, editedRange: NSRange(location: range.location, length: newLength), changeInLength: newLength - range.length)
            XCTAssertEqual(index.lineStarts, LineIndex(text: text as NSString).lineStarts, "after replacing \(range) with \(replacement.debugDescription)")
        }
    }
}
