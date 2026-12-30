import SwiftUI
import UniformTypeIdentifiers

/// State of one window: open tabs, find widget and pending UI.
@Observable
final class WorkspaceModel {
    private(set) var documents: [EditorDocument] = []
    var activeID: EditorDocument.ID? {
        didSet { if activeID != oldValue { activeDidChange(from: oldValue) } }
    }
    let find = FindModel()
    let settings = EditorSettings.shared
    let drafts = DraftStore.shared
    let recentFiles = RecentFilesStore.shared

    // Presentation state driven by commands.
    var isImporting = false
    var isExporting = false
    var isGoToLinePresented = false
    var isSettingsPresented = false
    /// The Files panel (unsaved drafts and recent files). Shown when a window opens.
    var isSidebarVisible = true
    var pendingClose: EditorDocument?
    var errorMessage: String?
    /// A temporary file being shown in the share sheet.
    var sharedFile: SharedFile?

    @ObservationIgnored private var editors: [EditorDocument.ID: EditorViewController] = [:]
    @ObservationIgnored private var exportRequest: ExportRequest?

    private enum ExportRequest {
        /// Save As: the document moves to the chosen location.
        case document(EditorDocument)
        /// Save a Copy: the bytes are written elsewhere and nothing open changes.
        case copy(Data, name: String)
    }

    var activeDocument: EditorDocument? {
        documents.first { $0.id == activeID }
    }

    var activeEditor: EditorViewController? {
        activeDocument.map(editor(for:))
    }

    /// File types offered by Open File.
    static let openableContentTypes: [UTType] = [.text, .sourceCode, .data, .item]

    init() {
        #if DEBUG
        resetStateIfRequested()
        openLaunchArgumentPaths()
        #endif
    }

    #if DEBUG
    /// Development hook: `-DebugOpenFiles <a,b>` opens paths at launch,
    /// so the app can be exercised in the simulator without the document picker.
    private func openLaunchArgumentPaths() {
        if let files = UserDefaults.standard.string(forKey: "DebugOpenFiles") {
            files.split(separator: ",").forEach { open(URL(fileURLWithPath: String($0))) }
            isSidebarVisible = documents.isEmpty
        }
    }

    /// Development hook: `-DebugResetState YES` discards drafts and recent files, so UI tests start clean.
    private func resetStateIfRequested() {
        guard UserDefaults.standard.bool(forKey: "DebugResetState") else { return }
        drafts.removeAll()
        recentFiles.removeAll()
    }
    #endif

    // MARK: Editors

    func editor(for document: EditorDocument) -> EditorViewController {
        if let existing = editors[document.id] { return existing }
        let controller = EditorViewController(document: document)
        controller.onTextChange = { [weak self, weak controller] in
            guard let self, let controller else { return }
            if controller.document.isUntitled { drafts.scheduleSave(controller.document) }
            if find.editor === controller { find.scheduleUpdate() }
        }
        controller.onEscape = { [weak self] in
            guard let self, find.isVisible else { return }
            find.hide()
        }
        controller.onFindRequested = { [weak self] in self?.showFind(replace: false) }
        controller.onFindAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .find: showFind(replace: false)
            case .replace: showFind(replace: true)
            case .next: find.findNext()
            case .previous: find.findPrevious()
            }
        }
        editors[document.id] = controller
        return controller
    }

    private func activeDidChange(from oldID: EditorDocument.ID?) {
        let wasEditing = oldID.flatMap { editors[$0] }?.textView.isFirstResponder ?? false
        find.editor = activeEditor
        if wasEditing {
            DispatchQueue.main.async { [weak self] in self?.activeEditor?.textView.becomeFirstResponder() }
        }
    }

    func applySettings() {
        editors.values.forEach { $0.applySettings() }
    }

    // MARK: Opening

    func newFile() {
        let document = EditorDocument(untitledName: nextUntitledName())
        documents.append(document)
        activeID = document.id
        isSidebarVisible = false
        DispatchQueue.main.async { [weak self] in self?.activeEditor?.textView.becomeFirstResponder() }
    }

    /// The lowest "Untitled-N" not used by an open tab or a saved draft.
    private func nextUntitledName() -> String {
        let used = Set(documents.map(\.displayName) + drafts.drafts.map(\.name))
        var number = 1
        while used.contains("Untitled-\(number)") { number += 1 }
        return "Untitled-\(number)"
    }

    func open(_ url: URL) {
        if let existing = documents.first(where: { $0.matches(url) }) {
            activeID = existing.id
            return
        }
        do {
            let decoded = try TextFileIO.read(url)
            insert(EditorDocument(url: url, decoded: decoded))
            recentFiles.add(url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openRecent(_ file: RecentFile) {
        do {
            open(try recentFiles.resolve(file))
        } catch {
            recentFiles.remove(file)
            errorMessage = "“\(file.name)” couldn't be opened. It may have been moved or deleted."
        }
    }

    /// Reopens an unsaved document from a previous session.
    func openDraft(_ draft: Draft) {
        if documents.contains(where: { $0.id == draft.id }) {
            activeID = draft.id
            return
        }
        if WorkspaceRegistry.allWorkspaces.contains(where: { $0 !== self && $0.documents.contains { $0.id == draft.id } }) {
            errorMessage = "“\(draft.name)” is already open in another window."
            return
        }
        guard let text = drafts.text(for: draft.id) else {
            drafts.remove(draft.id)
            errorMessage = "“\(draft.name)” couldn't be restored."
            return
        }
        insert(EditorDocument(draft: draft, text: text))
    }

    /// Deletes a draft, closing its tab without asking if it's open in this window.
    func discardDraft(_ draft: Draft) {
        if let document = documents.first(where: { $0.id == draft.id }) {
            close(document)
        } else {
            drafts.remove(draft.id)
        }
    }

    private func insert(_ document: EditorDocument) {
        // Replace a pristine, empty Untitled tab like VS Code does.
        if let active = activeDocument, active.isUntitled, !active.isDirty, active.text.isEmpty,
           let index = documents.firstIndex(where: { $0.id == active.id }) {
            editors[active.id] = nil
            documents[index] = document
        } else {
            documents.append(document)
        }
        activeID = document.id
    }

    func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls): urls.forEach(open)
        case .failure(let error): errorMessage = error.localizedDescription
        }
    }

    // MARK: Saving

    func saveActive() {
        guard let document = activeDocument else { return }
        save(document)
    }

    /// Saves in place, or asks for a location if the document is untitled. Returns `false` if it couldn't save now.
    @discardableResult
    func save(_ document: EditorDocument) -> Bool {
        if document.isUntitled {
            saveAs(document)
            return false
        }
        do {
            try document.save()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func saveAs(_ document: EditorDocument? = nil) {
        guard let document = document ?? activeDocument else { return }
        exportRequest = .document(document)
        isExporting = true
    }

    private var currentExport: ExportRequest? {
        exportRequest ?? activeDocument.map(ExportRequest.document)
    }

    var exportDocument: TextExportDocument? {
        switch currentExport {
        case .document(let target):
            try? TextExportDocument(data: Self.encodedContents(of: target))
        case .copy(let data, _):
            TextExportDocument(data: data)
        case nil:
            nil
        }
    }

    var exportFilename: String {
        switch currentExport {
        case .document(let target): Self.fileName(for: target)
        case .copy(_, let name): name
        case nil: "Untitled.txt"
        }
    }

    func handleExport(_ result: Result<URL, Error>) {
        defer { exportRequest = nil }
        switch result {
        case .success(let url):
            guard case .document(let target) = currentExport else {
                recentFiles.add(url)
                return
            }
            let languageWasDetected = target.language == .plainText
            drafts.remove(target.id)
            target.didSave(to: url)
            recentFiles.add(url)
            if languageWasDetected, target.language != .plainText {
                editors[target.id]?.setLanguage(target.language)
            }
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    private static func encodedContents(of document: EditorDocument) throws -> Data {
        try TextFileIO.encode(document.text, encoding: document.encoding, lineEnding: document.lineEnding,
                              fileName: document.displayName)
    }

    /// The document's name, with an extension for its language if it doesn't have one yet.
    private static func fileName(for document: EditorDocument) -> String {
        let name = document.displayName
        return (name as NSString).pathExtension.isEmpty ? "\(name).\(document.language.fileExtension)" : name
    }

    // MARK: Files panel actions

    /// Saves an unsaved draft to a file, opening it first if needed.
    func saveDraft(_ draft: Draft) {
        openDraft(draft)
        if let document = documents.first(where: { $0.id == draft.id }) { saveAs(document) }
    }

    /// The open tab for a recent file, if any.
    func document(for file: RecentFile) -> EditorDocument? {
        documents.first { $0.matches(URL(fileURLWithPath: file.path)) }
    }

    /// Saves a recent file's unsaved changes, or saves a copy of it somewhere else.
    func saveRecent(_ file: RecentFile) {
        if let document = document(for: file), document.isDirty {
            save(document)
            return
        }
        do {
            let data = try TextFileIO.coordinatedRead(recentFiles.resolve(file))
            exportRequest = .copy(data, name: file.name)
            isExporting = true
        } catch {
            errorMessage = "“\(file.name)” couldn't be read. It may have been moved or deleted."
        }
    }

    func shareDraft(_ draft: Draft) {
        do {
            if let document = documents.first(where: { $0.id == draft.id }) {
                try share(Self.encodedContents(of: document), name: Self.fileName(for: document))
            } else if let text = drafts.text(for: draft.id) {
                let name = "\(draft.name).\(draft.language.fileExtension)"
                try share(TextFileIO.encode(text, encoding: .utf8, lineEnding: draft.lineEnding), name: name)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Shares what's in the editor if the file is open, otherwise the file as saved.
    func shareRecent(_ file: RecentFile) {
        do {
            if let document = document(for: file) {
                try share(Self.encodedContents(of: document), name: file.name)
            } else {
                try share(TextFileIO.coordinatedRead(recentFiles.resolve(file)), name: file.name)
            }
        } catch {
            errorMessage = "“\(file.name)” couldn't be shared: \(error.localizedDescription)"
        }
    }

    /// Writes a temporary copy for the share sheet, so other apps get a proper file name.
    private func share(_ data: Data, name: String) throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Share", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        sharedFile = SharedFile(url: url)
    }

    func shareDidFinish() {
        if let folder = sharedFile?.url.deletingLastPathComponent() {
            try? FileManager.default.removeItem(at: folder)
        }
        sharedFile = nil
    }

    // MARK: Shared from other apps

    /// Opens text and files sent from other apps' share sheets as new unsaved tabs.
    func importSharedItems() {
        for item in SharedInbox.takeAll() {
            do {
                let decoded = try TextFileIO.decode(item.data, fileName: item.name ?? "Shared text")
                let document = EditorDocument(untitledName: item.name ?? nextUntitledName(), decoded: decoded)
                insert(document)
                drafts.save(document)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: Closing

    func requestClose(_ document: EditorDocument) {
        if document.isDirty {
            pendingClose = document
        } else {
            close(document)
        }
    }

    func closeActive() {
        if let document = activeDocument { requestClose(document) }
    }

    func close(_ document: EditorDocument) {
        guard let index = documents.firstIndex(where: { $0.id == document.id }) else { return }
        let wasActive = document.id == activeID
        documents.remove(at: index)
        if document.isUntitled { drafts.remove(document.id) }
        editors[document.id]?.document.textStorage.delegate = nil
        editors[document.id] = nil
        if wasActive {
            activeID = documents.isEmpty ? nil : documents[min(index, documents.count - 1)].id
        }
        if pendingClose?.id == document.id { pendingClose = nil }
    }

    func saveAndClose(_ document: EditorDocument) {
        if save(document) { close(document) }
    }

    func closeOthers(_ document: EditorDocument) {
        documents.filter { $0.id != document.id }.forEach(requestCloseQuietly)
        activeID = document.id
    }

    func closeToTheRight(_ document: EditorDocument) {
        guard let index = documents.firstIndex(where: { $0.id == document.id }) else { return }
        documents[(index + 1)...].forEach(requestCloseQuietly)
    }

    func closeSaved() {
        documents.filter { !$0.isDirty }.forEach(close)
    }

    /// Closes clean documents; dirty ones are kept open (they need an explicit decision).
    private func requestCloseQuietly(_ document: EditorDocument) {
        if !document.isDirty { close(document) }
    }

    // MARK: Tabs

    func selectNextTab(offset: Int) {
        guard !documents.isEmpty else { return }
        let index = documents.firstIndex { $0.id == activeID } ?? 0
        let next = (index + offset + documents.count) % documents.count
        activeID = documents[next].id
    }

    func moveTab(_ id: EditorDocument.ID, before target: EditorDocument.ID) {
        guard id != target,
              let from = documents.firstIndex(where: { $0.id == id }),
              let to = documents.firstIndex(where: { $0.id == target }) else { return }
        let document = documents.remove(at: from)
        documents.insert(document, at: to)
    }

    // MARK: Find / navigation

    func togglePreview() {
        guard let document = activeDocument, document.canPreview else { return }
        document.isPreviewing.toggle()
        if document.isPreviewing {
            if find.isVisible { find.hide() }
            activeEditor?.textView.resignFirstResponder()
        }
    }

    func showFind(replace: Bool) {
        guard activeEditor != nil, activeDocument?.isPreviewing != true else { return }
        find.editor = activeEditor
        find.show(replace: replace)
    }

    func goTo(line: Int, column: Int) {
        activeEditor?.goTo(line: line, column: column)
    }

    func setLanguage(_ language: Language) {
        activeEditor?.setLanguage(language)
        if let document = activeDocument, document.isUntitled { drafts.scheduleSave(document) }
    }

    func setLineEnding(_ lineEnding: LineEnding) {
        guard let document = activeDocument, document.lineEnding != lineEnding else { return }
        document.lineEnding = lineEnding
        document.isDirty = true
        if document.isUntitled { drafts.scheduleSave(document) }
    }
}

struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// Wraps already-encoded bytes for `fileExporter`.
struct TextExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText]
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
