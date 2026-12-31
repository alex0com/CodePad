# Built-in HTML / Markdown preview

## Context
iOS won't open local `.html` files in a browser, and there's no system Markdown viewer, so users have no way to see what the file they're editing actually looks like. Add a Preview toggle for HTML and Markdown documents that swaps the editor for a rendered `WKWebView`, and swaps back when toggled off.

The approach: render the document's **in-memory text** (unsaved edits included), not the file on disk. The preview replaces the editor while it's on, so there's no live-sync problem: each time you open the preview it shows the current text.

## Changes

### 1. `CodePad/Model/EditorDocument.swift`
- Add `var isPreviewing = false` (observable, so the view updates).
- Add `var canPreview: Bool { language == .html || language == .markdown }`.

### 2. New file `CodePad/Editor/PreviewView.swift` (~60 lines)
- `struct PreviewView: UIViewRepresentable` taking `document: EditorDocument`.
- `makeUIView`: `WKWebView` using `WKWebsiteDataStore.nonPersistent()`.
- On appear, load once:
  - **HTML:** `webView.loadHTMLString(document.text, baseURL: document.url?.deletingLastPathComponent())`
  - **Markdown:** wrap the text in a small HTML template that loads the bundled `marked.min.js`, passes the source in as a JSON-encoded string literal (`JSONEncoder` on `[text]` so quotes and `</script>` are escaped safely), and sets `document.body.innerHTML = marked.parse(src)`. Add a short `<style>` with system font, `color-scheme: light dark`, a readable max-width, and `pre`/`code`/table styling.
- `updateUIView` reloads only if the document id changed (store the last-loaded id in a Coordinator).

### 3. New resource `CodePad/Resources/marked.min.js`
- Vendor marked (MIT, about 40 KB, no network needed at runtime) and keep the license header. XcodeGen adds it automatically because `CodePad/` is already a source path in `project.yml`; run `xcodegen` afterwards.
- Why: on iOS 17, `AttributedString(markdown:)` parses block elements but doesn't lay out headings, lists, code blocks or tables. A hand-written converter would be more code to maintain than one vendored file.

### 4. `CodePad/UI/ContentView.swift`, `EditorArea.editorColumn`
- In the `ZStack`: show `PreviewView(document:)` when `document.isPreviewing && document.canPreview`, and `EditorView` plus the find bar otherwise.
- Toolbar (`topBarTrailing`): when `activeDocument?.canPreview`, add a toggle button. Use `"eye"` / `"pencil"` icons with labels "Preview" / "Edit", and help text "Toggle Preview (⇧⌘V)".
- Hide Find while previewing (call `workspace.find.hide()` when the toggle turns preview on, and disable the Find button).

### 5. `CodePad/App/AppCommands.swift`
- In the `CommandGroup(replacing: .sidebar)` (View menu), add "Toggle Preview" with ⇧⌘V (VS Code's shortcut), disabled unless `workspace?.activeDocument?.canPreview == true`.
- Add a small `WorkspaceModel.togglePreview()` helper in `CodePad/Model/WorkspaceModel.swift` so the toolbar and the menu share one code path (toggle the flag and hide find).

## Known limitation (by design, to keep it minimal)
Relative resources such as `<img src="logo.png">` or `<link href="style.css">` usually won't load for files opened through the Files app. The sandbox only grants access to the file you picked, not its folder. Inline CSS/JS and `https://` resources work. Fixing this would need folder-level access (opening a folder via the document picker), which is out of scope.

## Verification
1. `xcodegen && xcodebuild -scheme CodePad -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' build`
2. Run in the simulator:
   - New file, Save As `test.html` with `<h1>Hi</h1><script>document.body.append('js ok')</script>`. Tap Preview: the heading and "js ok" render. Tap Edit: the editor comes back with cursor and undo intact (the controller is cached in `WorkspaceModel.editors`).
   - `test.md` with headings, a list, a fenced code block, a table and a line containing `</script>`: everything renders and nothing breaks out of the template.
   - Edit the text without saving, then preview again: the unsaved change shows.
   - `.swift` file: no Preview button, and the ⇧⌘V menu item is disabled.
   - Dark theme: the preview follows dark mode.
   - Switch tabs while previewing: each tab keeps its own preview/edit state.
3. Existing tests: `xcodebuild test -scheme CodePad ...` still pass.
