import Foundation

/// Text and files sent to CodePad from other apps' share sheets.
/// The share extension writes items into the App Group container, and the app opens each one
/// as a new unsaved tab the next time a window becomes active.
nonisolated enum SharedInbox {
    struct Item: Sendable {
        /// File name from the sending app, or `nil` for a text snippet.
        var name: String?
        var data: Data
    }

    private struct Metadata: Codable {
        var name: String?
    }

    /// Opens CodePad and tells it to pick up new items.
    static let openURL = URL(string: "codepad://inbox")!

    static var directory: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "CodePadAppGroup") as? String,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return nil }
        return container.appendingPathComponent("Inbox", isDirectory: true)
    }

    static func add(_ item: Item) throws {
        guard let directory else { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Millisecond prefix keeps items in the order they were shared.
        let stem = "\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString)"
        try item.data.write(to: directory.appendingPathComponent(stem + ".data"), options: .atomic)
        // The metadata file is written last and marks the item as complete.
        let metadata = try JSONEncoder().encode(Metadata(name: item.name))
        try metadata.write(to: directory.appendingPathComponent(stem + ".json"), options: .atomic)
    }

    /// Returns the waiting items, oldest first, and removes them from the inbox.
    static func takeAll() -> [Item] {
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return [] }
        let metadataFiles = files.filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return metadataFiles.compactMap { metadataURL in
            let dataURL = metadataURL.deletingPathExtension().appendingPathExtension("data")
            defer {
                try? FileManager.default.removeItem(at: metadataURL)
                try? FileManager.default.removeItem(at: dataURL)
            }
            guard let metadata = try? JSONDecoder().decode(Metadata.self, from: Data(contentsOf: metadataURL)),
                  let data = try? Data(contentsOf: dataURL)
            else { return nil }
            return Item(name: metadata.name, data: data)
        }
    }
}
