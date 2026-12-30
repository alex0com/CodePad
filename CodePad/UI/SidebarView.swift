import SwiftUI

/// The Files panel: unsaved new files kept from earlier sessions, and recently opened files.
/// It is the split view's sidebar on iPad and the root list on iPhone.
struct SidebarView: View {
    let workspace: WorkspaceModel
    @State private var selection: SidebarItem?
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var drafts: [Draft] { workspace.drafts.drafts }
    private var recentFiles: [RecentFile] { workspace.recentFiles.files }

    var body: some View {
        fileList
            .overlay {
                if drafts.isEmpty && recentFiles.isEmpty { emptyState }
            }
            .navigationTitle("Files")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Open File…", systemImage: "folder") { workspace.isImporting = true }
                        .help("Open File (⌘O)")
                    Button("New File", systemImage: "square.and.pencil") { workspace.newFile() }
                        .help("New File (⌘N)")
                }
            }
            .onChange(of: selection) { _, item in open(item) }
            .onChange(of: activeItem, initial: true) { _, item in
                // iPhone lists don't keep a selection; the open file is the pushed screen.
                if sizeClass != .compact, selection != item { selection = item }
            }
            .onChange(of: workspace.isSidebarVisible) { _, visible in
                if visible, sizeClass == .compact { selection = nil }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sidebar")
    }

    @ViewBuilder
    private var fileList: some View {
        let list = List(selection: $selection) {
            if !drafts.isEmpty {
                Section("Unsaved") {
                    ForEach(drafts, content: draftRow)
                }
            }
            if !recentFiles.isEmpty {
                Section {
                    ForEach(recentFiles, content: recentRow)
                } header: {
                    HStack {
                        Text("Recent")
                        Spacer()
                        Button("Clear") { workspace.recentFiles.removeAll() }
                            .textCase(nil)
                            .accessibilityLabel("Clear Recent Files")
                    }
                }
            }
        }
        if sizeClass == .compact {
            list.listStyle(.insetGrouped)
        } else {
            list.listStyle(.sidebar)
        }
    }

    private func draftRow(_ draft: Draft) -> some View {
        FileRow(title: draft.name, subtitle: draft.preview, symbol: draft.language.symbolName, isUnsaved: true)
            .tag(SidebarItem.draft(draft.id))
            // No full swipe: deleting a draft can't be undone.
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button("Delete", systemImage: "trash", role: .destructive) { workspace.discardDraft(draft) }
            }
            .contextMenu {
                Button("Save…", systemImage: "square.and.arrow.down") { workspace.saveDraft(draft) }
                Button("Share…", systemImage: "square.and.arrow.up") { workspace.shareDraft(draft) }
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive) { workspace.discardDraft(draft) }
            }
            .help("Unsaved, edited \(draft.modified.formatted(.relative(presentation: .named)))")
    }

    private func recentRow(_ file: RecentFile) -> some View {
        FileRow(title: file.name, subtitle: file.location, symbol: Language.detect(fileName: file.name).symbolName)
            .tag(SidebarItem.recent(file.id))
            .swipeActions(edge: .trailing) {
                Button("Remove", systemImage: "trash", role: .destructive) { workspace.recentFiles.remove(file) }
            }
            .contextMenu {
                if workspace.document(for: file)?.isDirty == true {
                    Button("Save", systemImage: "square.and.arrow.down") { workspace.saveRecent(file) }
                } else {
                    Button("Save a Copy…", systemImage: "square.and.arrow.down.on.square") { workspace.saveRecent(file) }
                }
                Button("Share…", systemImage: "square.and.arrow.up") { workspace.shareRecent(file) }
                Button("Copy Path", systemImage: "doc.on.doc") { UIPasteboard.general.string = file.path }
                Divider()
                Button("Remove from Recent", systemImage: "trash", role: .destructive) { workspace.recentFiles.remove(file) }
            }
            .help(file.path)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Files", systemImage: "doc.on.doc")
        } description: {
            Text("New files you haven't saved and files you open will appear here.")
        } actions: {
            // On iPad the empty editor beside the list already offers these.
            if sizeClass == .compact {
                Button("New File") { workspace.newFile() }
                    .buttonStyle(.borderedProminent)
                Button("Open File…") { workspace.isImporting = true }
            }
        }
    }

    /// The row matching the active editor tab, if it's listed.
    private var activeItem: SidebarItem? {
        guard let document = workspace.activeDocument else { return nil }
        if drafts.contains(where: { $0.id == document.id }) { return .draft(document.id) }
        return recentFiles.first { workspace.document(for: $0) === document }.map { .recent($0.id) }
    }

    private func open(_ item: SidebarItem?) {
        guard let item, item != activeItem || sizeClass == .compact else { return }
        switch item {
        case .draft(let id):
            guard let draft = drafts.first(where: { $0.id == id }) else { return }
            workspace.openDraft(draft)
        case .recent(let path):
            guard let file = recentFiles.first(where: { $0.id == path }) else { return }
            workspace.openRecent(file)
        }
        if sizeClass == .compact, workspace.activeDocument != nil { workspace.isSidebarVisible = false }
    }
}

private enum SidebarItem: Hashable {
    case draft(Draft.ID)
    case recent(RecentFile.ID)
}

private struct FileRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    var isUnsaved = false

    var body: some View {
        Label {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if isUnsaved {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("unsaved")
                }
            }
        } icon: {
            Image(systemName: symbol)
        }
        .accessibilityElement(children: .combine)
    }
}
