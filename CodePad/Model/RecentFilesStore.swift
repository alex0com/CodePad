import Foundation

/// A recently opened file, remembered with a bookmark so it can be reopened after relaunch.
struct RecentFile: Codable, Identifiable, Equatable {
    var path: String
    var bookmark: Data
    var opened: Date

    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }

    /// The containing folder, shown under the file name.
    var location: String {
        let folder = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
        return folder == "com~apple~CloudDocs" ? "iCloud Drive" : folder
    }
}

/// Recently opened files, shared by every window and persisted in `UserDefaults`.
@Observable
final class RecentFilesStore {
    static let shared = RecentFilesStore()
    static let limit = 20
    private static let key = "recentFiles"

    /// Most recent first.
    private(set) var files: [RecentFile] = []

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([RecentFile].self, from: data) {
            files = saved
        }
    }

    func add(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let bookmark = try? url.bookmarkData() else { return }

        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        files.removeAll { $0.path == path }
        files.insert(RecentFile(path: path, bookmark: bookmark, opened: .now), at: 0)
        files = Array(files.prefix(Self.limit))
        persist()
    }

    func resolve(_ file: RecentFile) throws -> URL {
        var isStale = false
        return try URL(resolvingBookmarkData: file.bookmark, bookmarkDataIsStale: &isStale)
    }

    func remove(_ file: RecentFile) {
        files.removeAll { $0.id == file.id }
        persist()
    }

    func removeAll() {
        files.removeAll()
        persist()
    }

    private func persist() {
        defaults.set(try? JSONEncoder().encode(files), forKey: Self.key)
    }
}
