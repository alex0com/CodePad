import XCTest
@testable import CodePad

final class SearchEngineTests: XCTestCase {
    private func find(_ query: String, in text: String, _ options: SearchOptions = SearchOptions()) throws -> [String] {
        guard let regex = try SearchEngine.makeRegex(query: query, options: options) else { return [] }
        let ns = text as NSString
        return SearchEngine.findAll(regex, in: text).map { ns.substring(with: $0) }
    }

    private func replaceAll(_ query: String, with template: String, in text: String, _ options: SearchOptions = SearchOptions()) throws -> String {
        let regex = try XCTUnwrap(SearchEngine.makeRegex(query: query, options: options))
        guard let result = SearchEngine.replaceAll(regex, in: text, template: template, options: options) else { return text }
        return (text as NSString).replacingCharacters(in: result.span, with: result.replacement)
    }

    func testEmptyQueryHasNoRegex() throws {
        XCTAssertNil(try SearchEngine.makeRegex(query: "", options: SearchOptions()))
    }

    func testPlainTextIsCaseInsensitiveByDefault() throws {
        XCTAssertEqual(try find("foo", in: "Foo foo FOO"), ["Foo", "foo", "FOO"])
    }

    func testMatchCase() throws {
        XCTAssertEqual(try find("foo", in: "Foo foo FOO", SearchOptions(matchCase: true)), ["foo"])
    }

    func testPlainTextEscapesRegexCharacters() throws {
        XCTAssertEqual(try find("a.b(", in: "axb( a.b("), ["a.b("])
    }

    func testWholeWord() throws {
        let options = SearchOptions(wholeWord: true)
        XCTAssertEqual(try find("foo", in: "foo food afoo foo_bar foo.bar", options), ["foo", "foo"])
    }

    func testWholeWordWithSeparatorEdges() throws {
        // Like VS Code: a query that starts with a separator matches even after a word character.
        XCTAssertEqual(try find("(x", in: "f(x) g (x)", SearchOptions(wholeWord: true)), ["(x", "(x"])
    }

    func testRegex() throws {
        XCTAssertEqual(try find(#"\d+"#, in: "a1 b22 c333", SearchOptions(useRegex: true)), ["1", "22", "333"])
    }

    func testRegexAnchorsMatchLines() throws {
        XCTAssertEqual(try find("^b", in: "a\nb\nab", SearchOptions(matchCase: true, useRegex: true)), ["b"])
    }

    func testZeroLengthMatchesTerminate() throws {
        let regex = try XCTUnwrap(SearchEngine.makeRegex(query: "^", options: SearchOptions(useRegex: true)))
        XCTAssertEqual(SearchEngine.findAll(regex, in: "a\nb\nc").count, 3)
    }

    func testInvalidRegexThrows() {
        XCTAssertThrowsError(try SearchEngine.makeRegex(query: "(", options: SearchOptions(useRegex: true)))
    }

    func testMatchLimit() throws {
        let regex = try XCTUnwrap(SearchEngine.makeRegex(query: "a", options: SearchOptions()))
        XCTAssertEqual(SearchEngine.findAll(regex, in: String(repeating: "a", count: 100), limit: 10).count, 10)
    }

    func testSearchWithinRange() throws {
        let regex = try XCTUnwrap(SearchEngine.makeRegex(query: "x", options: SearchOptions()))
        XCTAssertEqual(SearchEngine.findAll(regex, in: "x x x x", range: NSRange(location: 1, length: 4)), [NSRange(location: 2, length: 1), NSRange(location: 4, length: 1)])
    }

    func testReplaceAllPlainTextIsLiteral() throws {
        XCTAssertEqual(try replaceAll("a", with: "$1\\n", in: "banana"), "b$1\\nn$1\\nn$1\\n")
    }

    func testReplaceAllWithCaptureGroups() throws {
        XCTAssertEqual(
            try replaceAll(#"(\w+)@(\w+)"#, with: "$2 at $1", in: "me@home you@work", SearchOptions(useRegex: true)),
            "home at me work at you"
        )
    }

    func testReplaceWholeMatchAndDollarEscape() throws {
        XCTAssertEqual(try replaceAll("b+", with: "[$&|$0|$$]", in: "abbc", SearchOptions(useRegex: true)), "a[bb|bb|$]c")
    }

    func testReplaceEscapes() throws {
        XCTAssertEqual(try replaceAll(",", with: "\\n\\t\\\\", in: "a,b", SearchOptions(useRegex: true)), "a\n\t\\b")
    }

    func testReplaceMissingGroupIsLiteral() throws {
        XCTAssertEqual(try replaceAll("(a)", with: "$5", in: "a", SearchOptions(useRegex: true)), "$5")
    }

    func testCaseModifiers() throws {
        let options = SearchOptions(useRegex: true)
        XCTAssertEqual(try replaceAll(#"(\w+)"#, with: #"\u$1"#, in: "hello", options), "Hello")
        XCTAssertEqual(try replaceAll(#"(\w+)"#, with: #"\U$1"#, in: "hello", options), "HELLO")
        XCTAssertEqual(try replaceAll(#"(\w+)"#, with: #"\l$1"#, in: "HELLO", options), "hELLO")
        XCTAssertEqual(try replaceAll(#"(\w+)"#, with: #"\L$1"#, in: "HELLO", options), "hello")
    }

    func testPreserveCase() {
        XCTAssertEqual(SearchEngine.preserveCase(of: "FOO", in: "bar"), "BAR")
        XCTAssertEqual(SearchEngine.preserveCase(of: "foo", in: "Bar"), "bar")
        XCTAssertEqual(SearchEngine.preserveCase(of: "Foo", in: "bar"), "Bar")
        XCTAssertEqual(SearchEngine.preserveCase(of: "fOO", in: "Bar"), "bar")
        XCTAssertEqual(SearchEngine.preserveCase(of: "Foo-Bar", in: "baz-qux"), "Baz-Qux")
        XCTAssertEqual(SearchEngine.preserveCase(of: "foo_Bar", in: "Baz_qux"), "baz_Qux")
    }

    func testReplaceAllWithPreserveCase() throws {
        XCTAssertEqual(
            try replaceAll("foo", with: "bar", in: "foo Foo FOO", SearchOptions(preserveCase: true)),
            "bar Bar BAR"
        )
    }

    func testReplaceAllWithinRangeOnly() throws {
        let regex = try XCTUnwrap(SearchEngine.makeRegex(query: "x", options: SearchOptions()))
        let text = "x x x x"
        let result = try XCTUnwrap(SearchEngine.replaceAll(regex, in: text, range: NSRange(location: 1, length: 4), template: "y", options: SearchOptions()))
        XCTAssertEqual((text as NSString).replacingCharacters(in: result.span, with: result.replacement), "x y y x")
        XCTAssertEqual(result.count, 2)
    }

    func testUnicodeRangesAreUTF16() throws {
        XCTAssertEqual(try find("é", in: "😀é"), ["é"])
        let regex = try XCTUnwrap(SearchEngine.makeRegex(query: "é", options: SearchOptions()))
        XCTAssertEqual(SearchEngine.findAll(regex, in: "😀é"), [NSRange(location: 2, length: 1)])
    }
}
