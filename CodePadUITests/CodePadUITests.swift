import XCTest

/// End-to-end tests driving the app with a hardware keyboard and touches.
@MainActor final class CodePadUITests: XCTestCase {
    private var app: XCUIApplication!
    private var directory: URL!
    private var swiftFile: URL { directory.appendingPathComponent("main.swift") }
    private var notesFile: URL { directory.appendingPathComponent("notes.txt") }
    private var longFile: URL { directory.appendingPathComponent("long.swift") }

    private let swiftSource = """
    struct Greeter {
        let name: String
        func greet(times: Int) -> String {
            return "Hello"
        }
    }
    let greeter = Greeter(name: "CodePad")
    print(greeter.greet(times: 3))
    """

    override func setUp() async throws {
        continueAfterFailure = false
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try swiftSource.write(to: swiftFile, atomically: true, encoding: .utf8)
        try "first line\nsecond line\n".write(to: notesFile, atomically: true, encoding: .utf8)
        let longLines = (0..<400).map { "    let value\($0) = compute(\"item \($0)\", count: \($0)) // a fairly long trailing comment \($0)" }
        try longLines.joined(separator: "\n").write(to: longFile, atomically: true, encoding: .utf8)

        app = XCUIApplication()
        app.launchArguments = ["-DebugResetState", "YES", "-DebugOpenFiles", "\(notesFile.path),\(swiftFile.path)"]
        app.launch()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var editor: XCUIElement { app.textViews["editor.textView"] }
    private var editorText: String { editor.value as? String ?? "" }
    private var findStatus: XCUIElement { app.staticTexts["find.status"] }

    private func waitForStatus(_ suffix: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "label ENDSWITH %@", suffix)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: findStatus)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 5), .completed, "status was \(findStatus.label)", file: file, line: line)
    }

    /// A tab in the tab bar. iOS 27 labels tabs "name, Close", so match the start of the label.
    private func tab(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    private func focusEditor() {
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
    }

    // Note: the headless simulator has no hardware keyboard, so menu shortcuts (⌘F, ⌃G, …) can't be
    // exercised here. These tests drive the same actions through the toolbar, accessory bar and status bar.

    private func openFind(replace: Bool = false) -> XCUIElement {
        if replace {
            app.buttons["More"].firstMatch.tap()
            app.buttons["Replace"].tap()
        } else {
            app.navigationBars.buttons["Find"].tap()
        }
        let query = app.textFields["find.query"]
        XCTAssertTrue(query.waitForExistence(timeout: 3))
        return query
    }

    private func accessory(_ label: String) -> XCUIElement {
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 3), "missing accessory button \(label)")
        return button
    }

    /// Tapping below the last line puts the cursor at the end of the document.
    private func moveToEnd() {
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
    }

    func testTypingMarksDirtyAndSaveWritesFile() throws {
        focusEditor()
        let save = app.navigationBars.buttons["Save"]
        XCTAssertFalse(save.isEnabled)

        moveToEnd()
        editor.typeText("\n// added")
        XCTAssertTrue(editorText.hasSuffix("// added"))
        XCTAssertTrue(save.isEnabled)

        save.tap()
        let saved = NSPredicate { _, _ in
            (try? String(contentsOf: self.swiftFile, encoding: .utf8))?.hasSuffix("// added") == true
        }
        wait(for: [XCTNSPredicateExpectation(predicate: saved, object: nil)], timeout: 5)
        XCTAssertFalse(save.isEnabled)
    }

    func testFindWithOptionsReplaceAllAndUndo() {
        focusEditor()
        let query = openFind()
        query.typeText("greet")
        waitForStatus("of 6")                     // greet, Greeter ×2, greeter ×2, greet

        app.buttons["Match Case"].tap()
        waitForStatus("of 4")
        app.buttons["Match Whole Word"].tap()
        waitForStatus("of 2")

        app.buttons["Next Match"].tap()
        waitForStatus("1 of 2")
        app.buttons["Next Match"].tap()
        waitForStatus("2 of 2")
        app.buttons["Next Match"].tap()
        waitForStatus("1 of 2")                   // wraps around
        app.buttons["Previous Match"].tap()
        waitForStatus("2 of 2")

        app.buttons["Toggle Replace"].tap()
        let replacement = app.textFields["find.replacement"]
        XCTAssertTrue(replacement.waitForExistence(timeout: 3))
        replacement.tap()
        replacement.typeText("welcome")
        app.buttons["Replace All"].tap()

        XCTAssertTrue(editorText.contains("func welcome(times: Int)"))
        XCTAssertTrue(editorText.contains("greeter.welcome(times: 3)"))
        XCTAssertTrue(editorText.contains("let greeter = Greeter"))
        waitForStatus("No results")

        // Closing the widget returns focus to the editor; one undo reverts the whole Replace All.
        app.buttons["Close Find"].tap()
        XCTAssertFalse(query.waitForExistence(timeout: 1))
        accessory("Undo").tap()
        XCTAssertEqual(editorText, swiftSource)
    }

    func testReplaceOneAtATime() {
        focusEditor()
        let query = openFind(replace: true)
        query.typeText("String")
        app.buttons["Match Case"].tap()
        waitForStatus("of 2")
        let replacement = app.textFields["find.replacement"]
        replacement.tap()
        replacement.typeText("Text")
        app.buttons["Replace"].tap()              // first press selects the first match
        app.buttons["Replace"].tap()              // second press replaces it
        waitForStatus("of 1")
        XCTAssertTrue(editorText.contains("let name: Text"))
        XCTAssertTrue(editorText.contains("-> String"))
    }

    func testRegexReplaceWithCaptureGroups() {
        focusEditor()
        let query = openFind(replace: true)
        app.buttons["Use Regular Expression"].tap()
        query.tap()
        query.typeText("(\\w+): (Int|String)")
        waitForStatus("of 2")

        let replacement = app.textFields["find.replacement"]
        replacement.tap()
        replacement.typeText("$2 $1")
        app.buttons["Replace All"].tap()
        XCTAssertTrue(editorText.contains("let String name"))
        XCTAssertTrue(editorText.contains("func greet(Int times)"))
    }

    func testInvalidRegexShowsError() {
        focusEditor()
        let query = openFind()
        app.buttons["Use Regular Expression"].tap()
        query.tap()
        query.typeText("(")
        waitForStatus("Error")
    }

    func testGoToLine() {
        focusEditor()
        app.buttons["Go to Line, Ln 1, Col 1"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.typeText("5:3")
        app.alerts.buttons["Go"].tap()
        XCTAssertTrue(app.buttons["Go to Line, Ln 5, Col 3"].waitForExistence(timeout: 3))
    }

    func testTabsKeepTheirOwnState() {
        XCTAssertTrue(app.navigationBars["main.swift"].waitForExistence(timeout: 5))
        focusEditor()
        editor.typeText("A")
        tab("notes.txt").tap()
        XCTAssertTrue(app.navigationBars["notes.txt"].waitForExistence(timeout: 3))
        XCTAssertEqual(editorText, "first line\nsecond line\n")

        tab("main.swift").tap()
        XCTAssertTrue(app.navigationBars["main.swift"].waitForExistence(timeout: 3))
        XCTAssertTrue(editorText.contains("A"))
        editor.tap()
        accessory("Undo").tap()
        XCTAssertEqual(editorText, swiftSource)
    }

    /// Regression: switching tabs while the on-screen keyboard was up hung the app in a SwiftUI
    /// update cycle on iOS 27. Only meaningful with the software keyboard, so skipped otherwise.
    func testSwitchingTabsWithKeyboardUp() throws {
        XCTAssertTrue(app.navigationBars["main.swift"].waitForExistence(timeout: 5))
        focusEditor()
        guard app.keyboards.firstMatch.waitForExistence(timeout: 3) else {
            throw XCTSkip("Needs the software keyboard (Simulator ▸ I/O ▸ Keyboard ▸ Connect Hardware Keyboard off)")
        }
        tab("notes.txt").tap()
        XCTAssertTrue(app.navigationBars["notes.txt"].waitForExistence(timeout: 3))
        tab("main.swift").tap()
        XCTAssertTrue(app.navigationBars["main.swift"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the keyboard should stay up across tab switches")
    }

    func testClosingDirtyTabAsks() {
        focusEditor()
        editor.typeText("x")
        app.buttons["Close, unsaved changes"].firstMatch.tap()
        let dontSave = app.buttons["Don't Save"]
        XCTAssertTrue(dontSave.waitForExistence(timeout: 3))
        dontSave.tap()
        XCTAssertTrue(app.navigationBars["notes.txt"].waitForExistence(timeout: 3))
        XCTAssertEqual(try? String(contentsOf: swiftFile, encoding: .utf8), swiftSource)
    }

    func testSelectAllCopyPaste() {
        focusEditor()
        accessory("Select All").tap()
        accessory("Copy").tap()
        moveToEnd()
        accessory("Paste").tap()
        let doubled = NSPredicate { _, _ in self.editorText == self.swiftSource + self.swiftSource }
        wait(for: [XCTNSPredicateExpectation(predicate: doubled, object: nil)], timeout: 5)
    }

    func testNewFileAutoIndentAndTab() {
        app.buttons["New File"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Untitled-1"].waitForExistence(timeout: 3))
        editor.tap()
        editor.typeText("if x {\ny\n")
        XCTAssertEqual(editorText, "if x {\n    y\n    ")
        editor.typeText("\t")
        XCTAssertEqual(editorText, "if x {\n    y\n        ")
        accessory("Tab").tap()
        XCTAssertEqual(editorText, "if x {\n    y\n            ")
    }

    func testAutoIndentBetweenBraces() {
        app.buttons["New File"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Untitled-1"].waitForExistence(timeout: 3))
        editor.tap()
        editor.typeText("{}")
        app.typeKey(.leftArrow, modifierFlags: [])
        editor.typeText("\nz")
        XCTAssertEqual(editorText, "{\n    z\n}")
    }

    func testOpenEditorsMenuSwitchesFiles() {
        XCTAssertTrue(app.navigationBars["main.swift"].waitForExistence(timeout: 5))
        app.buttons["Open Editors"].tap()
        app.buttons["notes.txt"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["notes.txt"].waitForExistence(timeout: 3))
        XCTAssertTrue(editorText.hasPrefix("first line"))
    }

    private var sidebar: XCUIElement { app.descendants(matching: .any).matching(identifier: "sidebar").firstMatch }

    /// A Files list row, found by the start of its "name, folder" label.
    private func sidebarButton(_ prefix: String) -> XCUIElement {
        sidebar.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    func testFilesPanelShowsOnLaunchAndClosesOnNewFile() {
        app.terminate()
        app.launchArguments = ["-DebugResetState", "YES"]
        app.launch()
        XCTAssertTrue(sidebar.waitForExistence(timeout: 5))

        app.buttons["New File"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Untitled-1"].waitForExistence(timeout: 3))
        XCTAssertTrue(sidebar.waitForNonExistence(timeout: 3))

        showFiles()
    }

    func testUnsavedNewFileSurvivesRelaunch() {
        app.buttons["New File"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Untitled-1"].waitForExistence(timeout: 3))
        editor.tap()
        editor.typeText("draft text")
        sleep(2)                                   // autosave runs after a pause in typing

        app.terminate()
        app.launchArguments = []
        app.launch()
        let draft = sidebarButton("Untitled-1")
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        draft.tap()
        XCTAssertTrue(app.navigationBars["Untitled-1"].waitForExistence(timeout: 3))
        XCTAssertEqual(editorText, "draft text")

        // Discarding the changes deletes the draft.
        app.buttons["Close, unsaved changes"].firstMatch.tap()
        app.buttons["Don't Save"].tap()
        showFiles()
        XCTAssertFalse(sidebarButton("Untitled-1").exists)
    }

    func testRecentFilesReopenAfterRelaunch() {
        XCTAssertTrue(app.navigationBars["main.swift"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = []
        app.launch()
        let recent = sidebarButton("notes.txt")
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        recent.tap()
        XCTAssertTrue(app.navigationBars["notes.txt"].waitForExistence(timeout: 3))
        XCTAssertTrue(editorText.hasPrefix("first line"))
    }

    /// Shows the Files list: the sidebar toggle on iPad, or back from the editor on iPhone.
    private func showFiles() {
        // On iPhone, closing the last file already goes back to the list.
        if !sidebar.waitForExistence(timeout: 1) {
            let toggle = app.navigationBars.buttons["Show Sidebar"]
            if toggle.exists { toggle.tap() } else { app.navigationBars.buttons["BackButton"].tap() }
        }
        XCTAssertTrue(sidebar.waitForExistence(timeout: 3))
    }

    func testSwipeToDeleteDraft() {
        app.buttons["New File"].firstMatch.tap()
        editor.tap()
        editor.typeText("throwaway")
        sleep(2)                                   // autosave runs after a pause in typing
        showFiles()

        let draft = sidebarButton("Untitled-1")
        XCTAssertTrue(draft.waitForExistence(timeout: 3))
        draft.swipeLeft()
        sidebar.buttons["Delete"].tap()
        XCTAssertTrue(draft.waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.navigationBars["Untitled-1"].exists, "deleting a draft closes its tab")
    }

    func testLongPressRecentFileOffersSaveShareRemove() {
        showFiles()
        let recent = sidebarButton("notes.txt")
        XCTAssertTrue(recent.waitForExistence(timeout: 3))
        recent.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Save a Copy…"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Remove from Recent"].exists)
        app.buttons["Share…"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 5), "share sheet didn't appear")
    }

    /// Regression: plain-text files used to render in default black on the dark theme.
    func testPlainTextIsReadableInDarkTheme() throws {
        app.terminate()
        app.launchArguments = ["-DebugOpenFiles", notesFile.path, "-theme", "dark"]
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        sleep(1)
        let image = try XCTUnwrap(editor.screenshot().image.cgImage)
        XCTAssertGreaterThan(Self.brightPixelCount(in: image), 50, "expected light text on the dark background")
    }

    /// Switching to the dark theme while a file is open must redraw the text in light colors.
    func testSwitchingThemeAtRuntimeRedrawsText() throws {
        app.terminate()
        app.launchArguments = ["-DebugOpenFiles", notesFile.path, "-theme", "light"]
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        app.buttons["More"].firstMatch.tap()
        app.buttons["Settings"].tap()
        let themePicker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Theme'")).firstMatch
        XCTAssertTrue(themePicker.waitForExistence(timeout: 3))
        themePicker.tap()
        let dark = app.buttons.matching(NSPredicate(format: "label == 'Dark'")).firstMatch
        XCTAssertTrue(dark.waitForExistence(timeout: 3))
        dark.tap()
        app.buttons["Done"].tap()
        sleep(1)
        let image = try XCTUnwrap(editor.screenshot().image.cgImage)
        XCTAssertGreaterThan(Self.brightPixelCount(in: image), 50, "expected light text after switching to dark")
        // Leave the default theme for other tests.
        app.terminate()
        app.launchArguments = ["-theme", "system"]
        app.launch()
    }

    /// Counts pixels with high luminance (text drawn in a light color).
    private static func brightPixelCount(in image: CGImage) -> Int {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var count = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let luminance = 0.299 * Double(pixels[i]) + 0.587 * Double(pixels[i + 1]) + 0.114 * Double(pixels[i + 2])
            if luminance > 160 { count += 1 }
        }
        return count
    }

    /// The status bar's "Ln X, Col Y" after tapping the middle of the editor.
    private func positionAfterTappingCenter() -> (line: Int, column: Int) {
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        let status = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Go to Line'")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 3))
        let numbers = status.label.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        return (numbers.first ?? 0, numbers.dropFirst().first ?? 0)
    }

    /// Regression: with word wrap off, the editor fought UIKit layout and couldn't scroll.
    func testLongFileScrollsVerticallyAndHorizontally() {
        app.terminate()
        app.launchArguments = ["-DebugOpenFiles", longFile.path, "-wordWrap", "<false/>"]
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let start = Date()
        editor.swipeUp(velocity: .fast)
        editor.swipeUp(velocity: .fast)
        XCTAssertLessThan(Date().timeIntervalSince(start), 10, "scrolling is too slow")
        XCTAssertGreaterThan(positionAfterTappingCenter().line, 40, "vertical swipe didn't scroll")

        editor.swipeLeft(velocity: .fast)
        XCTAssertGreaterThan(positionAfterTappingCenter().column, 40, "horizontal swipe didn't scroll")
    }
}
