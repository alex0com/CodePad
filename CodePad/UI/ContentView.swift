import SwiftUI
import UniformTypeIdentifiers

/// Window layout: Files panel, tabs, editor (with find widget) and status bar.
struct ContentView: View {
    @State private var workspace = WorkspaceModel()
    @Bindable private var settings = EditorSettings.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            EditorArea(workspace: workspace)
        }
        .background(WindowRegistration(workspace: workspace))
        .preferredColorScheme(settings.theme.colorScheme)
        .focusedSceneValue(\.workspace, workspace)
        .onChange(of: settings.revision) { workspace.applySettings() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                workspace.importSharedItems()
            } else {
                // The app can be terminated without notice once it's in the background.
                workspace.drafts.flush()
            }
        }
        .onAppear { workspace.importSharedItems() }
        .onOpenURL { url in
            if url.scheme == SharedInbox.openURL.scheme {
                workspace.importSharedItems()
            } else {
                workspace.open(url)
            }
        }
        .sheet(item: $workspace.sharedFile, onDismiss: { workspace.shareDidFinish() }) { file in
            ActivityView(items: [file.url]) { workspace.sharedFile = nil }
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
        }
        .fileImporter(
            isPresented: $workspace.isImporting,
            allowedContentTypes: WorkspaceModel.openableContentTypes,
            allowsMultipleSelection: true
        ) { result in
            workspace.handleImport(result)
        }
        .fileExporter(
            isPresented: $workspace.isExporting,
            document: workspace.isExporting ? workspace.exportDocument : nil,
            contentType: .plainText,
            defaultFilename: workspace.exportFilename
        ) { result in
            workspace.handleExport(result)
        }
        .sheet(isPresented: $workspace.isSettingsPresented) {
            SettingsView()
        }
        .alert("Error", isPresented: Binding(get: { workspace.errorMessage != nil }, set: { if !$0 { workspace.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(workspace.errorMessage ?? "")
        }
        .confirmationDialog(
            "Do you want to save the changes you made to \(workspace.pendingClose?.displayName ?? "")?",
            isPresented: Binding(get: { workspace.pendingClose != nil }, set: { if !$0 { workspace.pendingClose = nil } }),
            titleVisibility: .visible
        ) {
            if let document = workspace.pendingClose {
                Button("Save") { workspace.saveAndClose(document) }
                Button("Don't Save", role: .destructive) { workspace.close(document) }
                Button("Cancel", role: .cancel) { workspace.pendingClose = nil }
            }
        } message: {
            Text("Your changes will be lost if you don't save them.")
        }
    }
}

/// The system share sheet.
private struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    let onComplete: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in
            if completed { onComplete() }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Registers the workspace with its window so UIKit menu commands can find it.
private struct WindowRegistration: UIViewRepresentable {
    let workspace: WorkspaceModel

    func makeUIView(context: Context) -> RegistrationView {
        RegistrationView(workspace: workspace)
    }

    func updateUIView(_ view: RegistrationView, context: Context) {}

    final class RegistrationView: UIView {
        let workspace: WorkspaceModel

        init(workspace: WorkspaceModel) {
            self.workspace = workspace
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { WorkspaceRegistry.register(workspace, for: window) }
        }
    }
}

private struct EditorArea: View {
    @Bindable var workspace: WorkspaceModel
    @State private var goToLineText = ""
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Group {
            if sizeClass == .compact {
                // iPhone: the panel slides over the editor.
                ZStack(alignment: .leading) {
                    editorColumn
                    if workspace.isSidebarVisible {
                        Color.black.opacity(0.3)
                            .ignoresSafeArea()
                            .onTapGesture { workspace.isSidebarVisible = false }
                            .accessibilityHidden(true)
                            .transition(.opacity)
                        SidebarView(workspace: workspace)
                            .containerRelativeFrame(.horizontal) { width, _ in min(320, width * 0.85) }
                            .transition(.move(edge: .leading))
                    }
                }
            } else {
                // iPad: the panel sits beside the editor.
                HStack(spacing: 0) {
                    if workspace.isSidebarVisible {
                        SidebarView(workspace: workspace)
                            .frame(width: 260)
                            .overlay(alignment: .trailing) { Divider() }
                            .transition(.move(edge: .leading))
                    }
                    editorColumn
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: workspace.isSidebarVisible)
        .onChange(of: workspace.activeID) { _, id in
            // On iPhone the panel covers the editor, so get it out of the way once a file opens.
            if sizeClass == .compact, id != nil { workspace.isSidebarVisible = false }
        }
        .navigationTitle(workspace.activeDocument?.displayName ?? "CodePad")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .alert("Go to Line", isPresented: $workspace.isGoToLinePresented) {
            TextField("Line[:Column]", text: $goToLineText)
                .keyboardType(.numbersAndPunctuation)
            Button("Go") { goToLine() }
            Button("Cancel", role: .cancel) { goToLineText = "" }
        } message: {
            if let document = workspace.activeDocument {
                Text("Current Line: \(document.cursorLine), Character: \(document.cursorColumn). Type a line number between 1 and \(document.lineCount) to navigate to.")
            }
        }
    }

    private var editorColumn: some View {
        VStack(spacing: 0) {
            if let document = workspace.activeDocument {
                TabBarView(workspace: workspace)
                Divider()
                ZStack(alignment: .topTrailing) {
                    EditorView(workspace: workspace, document: document)
                    if workspace.find.isVisible {
                        FindBarView(find: workspace.find)
                            .padding(.horizontal, 12)
                            .padding(.top, 4)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                StatusBarView(workspace: workspace, document: document)
            } else {
                WelcomeView(workspace: workspace)
            }
        }
        .background(Color(Theme.background).ignoresSafeArea())
        .animation(.easeOut(duration: 0.12), value: workspace.find.isVisible)
    }

    private func goToLine() {
        let parts = goToLineText.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        goToLineText = ""
        guard let line = parts.first else { return }
        workspace.goTo(line: line, column: parts.count > 1 ? parts[1] : 1)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(workspace.isSidebarVisible ? "Hide Files" : "Show Files", systemImage: "sidebar.left") {
                workspace.isSidebarVisible.toggle()
            }
            .help("Toggle Files Panel (⌘B)")
        }
        if workspace.documents.count > 1 {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Picker("Open Editors", selection: $workspace.activeID) {
                        ForEach(workspace.documents) { document in
                            Label(document.isDirty ? "● \(document.displayName)" : document.displayName,
                                  systemImage: document.language.symbolName)
                                .tag(Optional(document.id))
                        }
                    }
                } label: {
                    Image(systemName: "square.stack")
                }
                .accessibilityLabel("Open Editors")
                .help("Open Editors")
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if workspace.activeDocument != nil {
                Button("Find", systemImage: "magnifyingglass") { workspace.showFind(replace: false) }
                    .help("Find (⌘F)")
                Button("Save", systemImage: "square.and.arrow.down") { workspace.saveActive() }
                    .disabled(!(workspace.activeDocument?.isDirty ?? false) && !(workspace.activeDocument?.isUntitled ?? false))
                    .help("Save (⌘S)")
            }
            Menu {
                Section {
                    Button("New File", systemImage: "doc.badge.plus") { workspace.newFile() }
                    Button("Open File…", systemImage: "doc") { workspace.isImporting = true }
                }
                if workspace.activeDocument != nil {
                    Section {
                        Button("Save As…", systemImage: "square.and.arrow.down.on.square") { workspace.saveAs() }
                        Button("Replace", systemImage: "arrow.left.arrow.right") { workspace.showFind(replace: true) }
                        Button("Go to Line…", systemImage: "arrow.right.to.line") { workspace.isGoToLinePresented = true }
                    }
                }
                Section {
                    Button("Settings", systemImage: "gearshape") { workspace.isSettingsPresented = true }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("More")
            .help("More Actions")
        }
    }
}

/// Empty state with VS Code's "Start" actions.
private struct WelcomeView: View {
    let workspace: WorkspaceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("CodePad")
                .font(.system(size: 34, weight: .light))
            Text("Editing evolved, pocket-sized.")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 12) {
                Text("Start").font(.headline)
                Button("New File…", systemImage: "doc.badge.plus") { workspace.newFile() }
                    .help("New File (⌘N)")
                Button("Open File…", systemImage: "doc") { workspace.isImporting = true }
                    .help("Open File (⌘O)")
            }
            .padding(.top, 8)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private extension AppTheme {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
