import SwiftUI

/// The Files panel: unsaved new files kept from earlier sessions, and recently opened files.
struct SidebarView: View {
    let workspace: WorkspaceModel

    private var drafts: [Draft] { workspace.drafts.drafts }
    private var recentFiles: [RecentFile] { workspace.recentFiles.files }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if drafts.isEmpty && recentFiles.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .background(Color(Theme.sidebarBackground).ignoresSafeArea(edges: .bottom))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sidebar")
    }

    private var header: some View {
        HStack(spacing: 2) {
            Text("FILES")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Button("New File", systemImage: "doc.badge.plus") { workspace.newFile() }
                .help("New File (⌘N)")
            Button("Open File…", systemImage: "folder") { workspace.isImporting = true }
                .help("Open File (⌘O)")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(height: 36)
    }

    private var list: some View {
        List {
            if !drafts.isEmpty {
                Section {
                    ForEach(drafts) { draft in
                        Button { workspace.openDraft(draft) } label: {
                            SidebarRow(
                                title: draft.name,
                                subtitle: draft.preview,
                                symbol: draft.language.symbolName,
                                isUnsaved: true
                            )
                        }
                        .listRowBackground(rowBackground(isActive: workspace.activeID == draft.id))
                        // No full swipe: deleting a draft can't be undone.
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                workspace.discardDraft(draft)
                            }
                        }
                        .contextMenu {
                            Button("Save…", systemImage: "square.and.arrow.down") { workspace.saveDraft(draft) }
                            Button("Share…", systemImage: "square.and.arrow.up") { workspace.shareDraft(draft) }
                            Divider()
                            Button("Delete", systemImage: "trash", role: .destructive) { workspace.discardDraft(draft) }
                        }
                        .help("Unsaved, edited \(draft.modified.formatted(.relative(presentation: .named)))")
                    }
                } header: {
                    SectionHeader(title: "Unsaved")
                }
            }
            if !recentFiles.isEmpty {
                Section {
                    ForEach(recentFiles) { file in
                        Button { workspace.openRecent(file) } label: {
                            SidebarRow(
                                title: file.name,
                                subtitle: file.location,
                                symbol: Language.detect(fileName: file.name).symbolName
                            )
                        }
                        .listRowBackground(rowBackground(isActive: isActive(file)))
                        .swipeActions(edge: .trailing) {
                            Button("Remove", systemImage: "trash", role: .destructive) {
                                workspace.recentFiles.remove(file)
                            }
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
                            Button("Remove from Recent", systemImage: "trash", role: .destructive) {
                                workspace.recentFiles.remove(file)
                            }
                        }
                        .help(file.path)
                    }
                } header: {
                    SectionHeader(title: "Recent") {
                        Button("Clear") { workspace.recentFiles.removeAll() }
                            .font(.system(size: 11))
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Clear Recent Files")
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 40)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New files you haven't saved and files you open will appear here.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Button("New File", systemImage: "doc.badge.plus") { workspace.newFile() }
            Button("Open File…", systemImage: "doc") { workspace.isImporting = true }
            Spacer()
        }
        .font(.system(size: 14))
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func isActive(_ file: RecentFile) -> Bool {
        workspace.activeDocument.map { workspace.document(for: file) === $0 } ?? false
    }

    private func rowBackground(isActive: Bool) -> some View {
        isActive ? Color.accentColor.opacity(0.18) : Color.clear
    }
}

private struct SidebarRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    var isUnsaved = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                    .italic(isUnsaved)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if isUnsaved {
                Circle()
                    .fill(.secondary)
                    .frame(width: 7, height: 7)
                    .accessibilityLabel("unsaved")
            }
        }
        .contentShape(Rectangle())
    }
}

private struct SectionHeader<Accessory: View>: View {
    let title: String
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
            accessory
        }
    }
}

extension SectionHeader where Accessory == EmptyView {
    init(title: String) {
        self.init(title: title) { EmptyView() }
    }
}
