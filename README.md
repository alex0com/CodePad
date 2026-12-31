# CodePad

**[Join the TestFlight beta](https://testflight.apple.com/join/nduTwqJP)**

A lightweight, native code editor for iPad and iPhone, inspired by VS Code.

CodePad focuses on the essentials of editing code on iOS: fast syntax highlighting, VS Code-style
find & replace with regular expressions, multiple tabs, and full hardware keyboard support. It's
written in Swift with SwiftUI and UIKit (TextKit) and has no third-party dependencies.

<p align="center">
  <img src="docs/screenshots/ipad-dark.png" alt="CodePad on iPad in dark mode, with the find widget highlighting matches in a Swift file" width="100%">
</p>

<p align="center">
  <img src="docs/screenshots/ipad-light.png" alt="CodePad on iPad in light mode editing JavaScript" width="36%">
  &nbsp;
  <img src="docs/screenshots/iphone-dark.png" alt="CodePad on iPhone in dark mode editing Swift" width="27%">
  &nbsp;
  <img src="docs/screenshots/iphone-light.png" alt="CodePad on iPhone in light mode editing Python" width="27%">
</p>

## Features

- **Editor**: undo/redo, select all, cut/copy/paste, auto-indent (including between brackets),
  Tab/Shift-Tab to indent or outdent lines, line-number gutter, current-line highlight, optional word wrap
- **Find & replace** modeled on VS Code's find widget
  - Match case, whole word, regular expressions, find in selection
  - Match count ("2 of 15") and highlighted matches
  - Regex replacement with `$1`, `$&`, `\n`, `\t` and case modifiers `\u` `\U` `\l` `\L`
  - Preserve case when replacing; Replace All is a single undo step
- **Tabs**: unsaved-changes indicator, save prompts on close, drag to reorder, Close Others /
  Close to the Right / Close Saved, plus an Open Editors menu
- **Syntax highlighting** with VS Code's Dark+ and Light+ colors for Swift, JavaScript/TypeScript,
  Python, JSON, HTML/XML, CSS/SCSS, C/C++/Objective-C, Java/Kotlin, Go, Rust, shell scripts, YAML and Markdown
- **Files**: open and save files in place from the Files app (iCloud Drive, On My iPad/iPhone, and
  other providers); preserves encoding (UTF-8, UTF-8 BOM, UTF-16, Latin-1) and line endings (LF/CRLF)
- **Files panel**: shown when a window opens, lists unsaved new files and recently opened files.
  New files are autosaved as drafts in the app's private storage (not visible in the Files app), so
  quitting the app never loses them; a draft is deleted once it's saved to a file or closed with Don't Save
  - Swipe a draft to delete it, or a recent file to remove it from the list; long-press for Save, Share and Delete
- **Share to CodePad**: choose CodePad in another app's share sheet to open shared text or text files as new
  unsaved tabs. The share extension passes them to the app through an App Group container
- **Preview**: render HTML and Markdown tabs, unsaved edits included. Markdown uses a bundled copy of
  marked, so the preview works offline, and links open in Safari
- **Status bar**: cursor position, indentation, encoding, line endings and language mode
- **Go to Line**, light/dark/system theme, adjustable font size and tab size
- **Keyboard**: shortcuts for every command on iPad, a shortcuts bar (with pointer tooltips) above
  the iPad keyboard, and a scrolling key row with Tab, arrows and code symbols on iPhone
- Handles large files: highlighting runs in the background, and multi-megabyte files stay responsive

<p align="center">
  <img src="docs/screenshots/ipad-preview-html.png" alt="CodePad on iPad in light mode previewing an HTML page for a coffee roaster" width="36%">
  &nbsp;
  <img src="docs/screenshots/ipad-preview-markdown.png" alt="CodePad on iPad in dark mode previewing a Markdown README with a code block, a table and a task list" width="36%">
  &nbsp;
  <img src="docs/screenshots/iphone-preview-markdown.png" alt="CodePad on iPhone in dark mode previewing a Markdown README" width="22%">
</p>

### Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| New File / Open File… | ⌘N / ⌘O |
| Save / Save As… | ⌘S / ⇧⌘S |
| Close Editor | ⌘W |
| Find / Replace | ⌘F / ⌥⌘F |
| Find Next / Previous | ⌘G / ⇧⌘G (or Return / ⇧Return in the find field) |
| Go to Line | ⌃G |
| Toggle Preview | ⇧⌘V |
| Next / Previous Editor | ⇧⌘] / ⇧⌘[ |
| Indent / Outdent | Tab / ⇧Tab, or ⌘] / ⌘[ |
| Zoom In / Out / Reset | ⌘= / ⌘- / ⌘0 |
| Toggle Files Panel | ⌘B |
| Settings | ⌘, |

## Requirements

- Xcode 26 or later (Swift 6.2 toolchain)
- iOS / iPadOS 17.0 or later

## Building with Xcode

1. Clone the repository and open the project:

   ```sh
   git clone https://github.com/alex0com/CodePad.git
   cd CodePad
   open CodePad.xcodeproj
   ```

2. Select the **CodePad** scheme and an iPhone or iPad simulator, then choose **Product ▸ Run** (⌘R).
   No signing setup is needed for the simulator.

### Running on your own iPhone or iPad

Signing settings live in `Config/Signing.xcconfig`, which loads an optional, untracked
`Config/Local.xcconfig` for your personal values:

1. Copy the example file:

   ```sh
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```

2. Edit `Config/Local.xcconfig`:
   - `DEVELOPMENT_TEAM`: your team ID (Xcode ▸ Settings ▸ Accounts, or the Membership page on developer.apple.com)
   - `CODEPAD_BUNDLE_ID_PREFIX`: a reverse-DNS prefix you own, e.g. `com.yourname`

3. Connect your device, select it as the run destination in Xcode, and run. Xcode's automatic signing
   creates the provisioning profile. On first launch you may need to trust your developer certificate in
   **Settings ▸ General ▸ VPN & Device Management**.

With a free Apple ID (Personal Team), apps expire after 7 days and must be reinstalled from Xcode.

### Building from the command line

```sh
# Simulator build
xcodebuild -project CodePad.xcodeproj -scheme CodePad \
  -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M5)' build

# Device build (requires Config/Local.xcconfig)
xcodebuild -project CodePad.xcodeproj -scheme CodePad -configuration Release \
  -destination 'generic/platform=iOS' -allowProvisioningUpdates build
```

### Regenerating the Xcode project (optional)

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen).
If you add or remove files, or change build settings, edit `project.yml` and regenerate:

```sh
brew install xcodegen
xcodegen generate
```

## Running the tests

```sh
xcodebuild -project CodePad.xcodeproj -scheme CodePad \
  -destination 'platform=iOS Simulator,name=iPhone 17' test
```

- `CodePadTests`: unit tests for search & replace, text encodings and line endings, line indexing,
  language detection and the syntax grammars
- `CodePadUITests`: end-to-end tests that drive the app: typing and saving, find & replace with undo,
  tabs, Go to Line, clipboard actions, auto-indent, theme switching and scrolling large files

In Debug builds, the `-DebugOpenFiles <path>,<path>` launch argument opens files at launch so the UI
tests can skip the document picker.

## Project structure

```
CodePad/
├── App/        App entry point, menu commands and keyboard shortcuts
├── Model/      Documents, workspace (tabs), settings, file reading/writing
├── Editor/     Text view, line-number gutter, decorations, keyboard accessory bar
├── Search/     Search engine, find model and find widget
├── Syntax/     Language detection, grammars, highlighter and color theme
├── UI/         SwiftUI views: tab bar, status bar, settings
├── Resources/  Info.plist, entitlements and asset catalog
└── Shared/     Code shared with the share extension (the shared inbox)
Config/         Signing configuration (xcconfig)
CodePadShare/   Share extension ("CodePad" in other apps' share sheets)
CodePadTests/   Unit tests
CodePadUITests/ UI tests
```

## Acknowledgements

CodePad's behavior and color themes are modeled on [Visual Studio Code](https://github.com/microsoft/vscode)
and [VSCodium](https://github.com/VSCodium/vscodium). CodePad contains no code from those projects and is
not affiliated with or endorsed by Microsoft or the VSCodium project.
