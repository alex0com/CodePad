import XCTest
@testable import CodePad

/// Items left by the share extension open as new unsaved tabs.
@MainActor final class SharedInboxTests: XCTestCase {
    func testImportOpensSharedItemsAsUnsavedTabs() throws {
        XCTAssertNotNil(SharedInbox.directory, "App Group container unavailable")
        _ = SharedInbox.takeAll()
        try SharedInbox.add(.init(name: "script.py", data: Data("print('hi')\r\n".utf8)))
        try SharedInbox.add(.init(name: nil, data: Data("a snippet".utf8)))

        let workspace = WorkspaceModel()
        workspace.importSharedItems()
        defer { workspace.documents.forEach(workspace.close) }

        XCTAssertEqual(workspace.documents.count, 2)
        let script = workspace.documents[0]
        XCTAssertEqual(script.displayName, "script.py")
        XCTAssertEqual(script.language, .python)
        XCTAssertEqual(script.lineEnding, .crlf)
        XCTAssertEqual(script.text, "print('hi')\n")
        XCTAssertTrue(script.isUntitled && script.isDirty)

        let snippet = workspace.documents[1]
        XCTAssertTrue(snippet.displayName.hasPrefix("Untitled-"))
        XCTAssertEqual(snippet.text, "a snippet")
        XCTAssertEqual(workspace.activeID, snippet.id)

        // Imported items are kept as drafts, and the inbox is emptied.
        XCTAssertTrue(workspace.drafts.drafts.contains { $0.id == script.id })
        XCTAssertTrue(SharedInbox.takeAll().isEmpty)
    }
}
