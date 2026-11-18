import Foundation

/// An untitled document kept between launches.
struct Draft: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var language: Language
    var lineEnding: LineEnding
    var modified: Date
    /// First non-blank line, shown in the Files panel.
    var preview: String
}

extension Language: Codable {}
extension LineEnding: Codable {}

/// Autosaves untitled documents so they survive the app quitting ("hot exit").
/// Drafts live in Application Support, which isn't visible in the Files app, and are
/// removed once the document is saved to a real file or closed with Don't Save.
@Observable
final class DraftStore {
    static let shared = DraftStore()

    /// Newest first.
    private(set) var drafts: [Draft] = []

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private var pendingSaves: [UUID: DispatchWorkItem] = [:]
    private static let saveDelay: TimeInterval = 1

    private var indexURL: URL { directory.appendingPathComponent("drafts.json") }

    init(directory: URL? = nil) {
        self.directory = directory ?? URL.applicationSupportDirectory.appendingPathComponent("Drafts", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL),
           let saved = try? JSONDecoder().decode([Draft].self, from: data) {
            drafts = saved.filter { FileManager.default.fileExists(atPath: textURL(for: $0.id).path) }
        }
    }

    func text(for id: UUID) -> String? {
        try? String(contentsOf: textURL(for: id), encoding: .utf8)
    }

    /// Saves the document after a short pause in typing.
    func scheduleSave(_ document: EditorDocument) {
        pendingSaves[document.id]?.cancel()
        let work = DispatchWorkItem { [weak self, weak document] in
            guard let self, let document else { return }
            save(document)
        }
        pendingSaves[document.id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.saveDelay, execute: work)
    }

    /// Writes pending saves immediately, e.g. when the app moves to the background.
    func flush() {
        let pending = pendingSaves.values
        pendingSaves.removeAll()
        pending.forEach { $0.perform() }
    }

    func save(_ document: EditorDocument) {
        pendingSaves[document.id]?.cancel()
        pendingSaves[document.id] = nil
        guard document.isUntitled else { return }
        let text = document.text
        guard !text.isEmpty else {
            remove(document.id)
            return
        }
        // Autosave is best effort; a failed write keeps the previous draft.
        guard (try? text.write(to: textURL(for: document.id), atomically: true, encoding: .utf8)) != nil else { return }

        let draft = Draft(
            id: document.id,
            name: document.displayName,
            language: document.language,
            lineEnding: document.lineEnding,
            modified: .now,
            preview: Self.preview(of: text)
        )
        drafts.removeAll { $0.id == document.id }
        drafts.insert(draft, at: 0)
        writeIndex()
    }

    func remove(_ id: UUID) {
        pendingSaves[id]?.cancel()
        pendingSaves[id] = nil
        try? FileManager.default.removeItem(at: textURL(for: id))
        guard drafts.contains(where: { $0.id == id }) else { return }
        drafts.removeAll { $0.id == id }
        writeIndex()
    }

    func removeAll() {
        drafts.map(\.id).forEach(remove)
    }

    private func textURL(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).txt")
    }

    private func writeIndex() {
        try? JSONEncoder().encode(drafts).write(to: indexURL, options: .atomic)
    }

    private static func preview(of text: String) -> String {
        let line = text.prefix(2000)
            .split(separator: "\n")
            .first { !$0.allSatisfy(\.isWhitespace) } ?? ""
        return String(line.trimmingCharacters(in: .whitespaces).prefix(80))
    }
}
