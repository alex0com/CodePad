import SwiftUI
import UniformTypeIdentifiers

/// VS Code-style editor tabs: horizontally scrolling, dirty indicator, close button, drag to reorder.
struct TabBarView: View {
    @Bindable var workspace: WorkspaceModel

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(workspace.documents) { document in
                            TabItemView(workspace: workspace, document: document)
                                .id(document.id)
                        }
                    }
                }
                .onChange(of: workspace.activeID) { _, id in
                    guard let id else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
                }
            }
            Button {
                workspace.newFile()
            } label: {
                Image(systemName: "plus")
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("New File")
            .help("New File (⌘N)")
        }
        .frame(height: 36)
        .background(Color(Theme.tabBarBackground))
    }
}

private struct TabItemView: View {
    let workspace: WorkspaceModel
    let document: EditorDocument
    @State private var isHovering = false
    @State private var isDropTarget = false

    private var isActive: Bool { workspace.activeID == document.id }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: document.language.symbolName)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Text(document.displayName)
                .font(.system(size: 13))
                .italic(document.isUntitled && !document.isDirty)
                .lineLimit(1)
                .foregroundStyle(isActive ? .primary : .secondary)
            closeButton
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 36)
        .background(Color(isActive ? Theme.activeTab : Theme.inactiveTab))
        .overlay(alignment: .top) {
            if isActive { Rectangle().fill(Color.accentColor).frame(height: 2) }
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color(Theme.tabBarBackground)).frame(width: 1)
        }
        .overlay(alignment: .leading) {
            if isDropTarget { Rectangle().fill(Color.accentColor).frame(width: 2) }
        }
        .contentShape(Rectangle())
        .onTapGesture { workspace.activeID = document.id }
        .onHover { isHovering = $0 }
        .draggable(document.id.uuidString) {
            Text(document.displayName).padding(6).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        }
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first, let id = UUID(uuidString: raw) else { return false }
            withAnimation { workspace.moveTab(id, before: document.id) }
            return true
        } isTargeted: { isDropTarget = $0 }
        .contextMenu {
            Button("Close") { workspace.requestClose(document) }
            Button("Close Others") { workspace.closeOthers(document) }
            Button("Close to the Right") { workspace.closeToTheRight(document) }
            Button("Close Saved") { workspace.closeSaved() }
            if let url = document.url {
                Divider()
                Button("Copy Path") { UIPasteboard.general.string = url.path }
            }
        }
        .help(document.url?.path ?? document.displayName)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var closeButton: some View {
        Button {
            workspace.requestClose(document)
        } label: {
            Group {
                if document.isDirty && !isHovering {
                    Circle().frame(width: 8, height: 8)
                } else {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                }
            }
            .frame(width: 20, height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel(document.isDirty ? "Close, unsaved changes" : "Close")
        .help(document.isDirty ? "Close (⌘W) — unsaved changes" : "Close (⌘W)")
    }
}
