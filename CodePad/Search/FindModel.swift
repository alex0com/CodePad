import UIKit

/// State and actions of the find/replace widget for one window. Operates on the active editor.
@Observable
final class FindModel {
    var isVisible = false
    var isReplaceVisible = false
    var query = "" { didSet { if query != oldValue { scheduleUpdate() } } }
    var replacement = ""
    var options = SearchOptions() { didSet { if options != oldValue { scheduleUpdate() } } }
    /// When set, searching is limited to this range (VS Code's "Find in Selection").
    private(set) var scope: NSRange?

    private(set) var matches: [NSRange] = []
    private(set) var currentIndex: Int?
    private(set) var errorMessage: String?
    /// Incremented to ask the find field to take focus.
    private(set) var focusRequest = 0

    @ObservationIgnored weak var editor: EditorViewController? {
        didSet {
            if oldValue !== editor {
                oldValue?.setFindDecorations(matches: [], current: nil, scope: nil)
                scope = nil
                scheduleUpdate(immediately: true)
            }
        }
    }
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    var isInSelection: Bool { scope != nil }

    var statusText: String {
        if errorMessage != nil { return "Error" }
        if query.isEmpty { return "No results" }
        if matches.isEmpty { return "No results" }
        let count = matches.count >= SearchEngine.matchLimit ? "\(SearchEngine.matchLimit)+" : "\(matches.count)"
        if let currentIndex { return "\(currentIndex + 1) of \(count)" }
        return "? of \(count)"
    }

    // MARK: Showing

    func show(replace: Bool) {
        if let editor {
            let selection = editor.textView.selectedRange
            if selection.length > 0, selection.length < 500 {
                let selected = (editor.document.text as NSString).substring(with: selection)
                if !selected.contains("\n") {
                    query = options.useRegex ? NSRegularExpression.escapedPattern(for: selected) : selected
                }
            }
        }
        isVisible = true
        if replace { isReplaceVisible = true }
        focusRequest += 1
        scheduleUpdate(immediately: true)
    }

    func hide() {
        isVisible = false
        scope = nil
        editor?.setFindDecorations(matches: [], current: nil, scope: nil)
        editor?.textView.becomeFirstResponder()
    }

    func toggleInSelection() {
        if scope != nil {
            scope = nil
        } else if let editor, editor.textView.selectedRange.length > 0 {
            scope = editor.textView.selectedRange
        }
        scheduleUpdate(immediately: true)
    }

    // MARK: Searching

    /// Recomputes matches after a short debounce (text or query changed).
    func scheduleUpdate(immediately: Bool = false) {
        guard isVisible else { return }
        updateTask?.cancel()
        generation += 1
        let generation = generation
        guard let editor else {
            matches = []
            currentIndex = nil
            return
        }

        let text = editor.document.text
        let query = query
        let options = options
        if let current = scope, NSMaxRange(current) > (text as NSString).length {
            scope = nil
        }
        let scope = scope

        updateTask = Task { [weak self] in
            if !immediately {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
            }
            let result: Result<[NSRange], SearchError> = await Task.detached(priority: .userInitiated) {
                do {
                    guard let regex = try SearchEngine.makeRegex(query: query, options: options) else { return .success([]) }
                    return .success(SearchEngine.findAll(regex, in: text, range: scope))
                } catch let error as SearchError {
                    return .failure(error)
                } catch {
                    return .failure(.invalidPattern(error.localizedDescription))
                }
            }.value
            guard let self, !Task.isCancelled, self.generation == generation else { return }
            switch result {
            case .success(let ranges):
                errorMessage = nil
                matches = ranges
            case .failure(let error):
                errorMessage = error.errorDescription
                matches = []
            }
            updateCurrentIndex()
            refreshDecorations()
        }
    }

    /// The match at or after the cursor becomes current, without moving the selection.
    private func updateCurrentIndex() {
        guard let editor, !matches.isEmpty else {
            currentIndex = nil
            return
        }
        let selection = editor.textView.selectedRange
        if let exact = matches.firstIndex(of: selection) {
            currentIndex = exact
        } else {
            currentIndex = nil
        }
    }

    private func refreshDecorations() {
        editor?.setFindDecorations(matches: isVisible ? matches : [], current: currentIndex, scope: isVisible ? scope : nil)
    }

    /// Runs a search synchronously; used by navigation and replace so they act on fresh results.
    private func searchNow() -> NSRegularExpression? {
        updateTask?.cancel()
        generation += 1
        guard let editor else { return nil }
        do {
            guard let regex = try SearchEngine.makeRegex(query: query, options: options) else {
                matches = []
                errorMessage = nil
                return nil
            }
            errorMessage = nil
            matches = SearchEngine.findAll(regex, in: editor.document.text, range: scope)
            return regex
        } catch {
            errorMessage = (error as? SearchError)?.errorDescription
            matches = []
            return nil
        }
    }

    // MARK: Navigation

    func findNext() { move(forward: true) }
    func findPrevious() { move(forward: false) }

    private func move(forward: Bool) {
        guard let editor, !query.isEmpty else {
            if !isVisible { show(replace: false) }
            return
        }
        _ = searchNow()
        guard !matches.isEmpty else {
            currentIndex = nil
            refreshDecorations()
            return
        }
        let selection = editor.textView.selectedRange
        let index: Int
        if forward {
            let after = NSMaxRange(selection)
            index = matches.firstIndex { $0.location >= after && $0 != selection }
                ?? matches.firstIndex { $0.location > selection.location }
                ?? 0
        } else {
            index = matches.lastIndex { NSMaxRange($0) <= selection.location && $0 != selection }
                ?? matches.lastIndex { $0.location < selection.location }
                ?? matches.count - 1
        }
        currentIndex = index
        editor.select(matches[index])
        refreshDecorations()
    }

    // MARK: Replace

    /// Replaces the current match if it's selected, then moves to the next one (VS Code behavior).
    func replaceCurrent() {
        guard let editor, let regex = searchNow(), !matches.isEmpty else { return }
        let text = editor.document.text
        let selection = editor.textView.selectedRange

        guard matches.contains(selection),
              let match = regex.firstMatch(in: text, options: [.withTransparentBounds, .withoutAnchoringBounds], range: NSRange(location: selection.location, length: (text as NSString).length - selection.location)),
              match.range == selection else {
            move(forward: true)
            return
        }
        let newText = SearchEngine.replacement(for: match, in: text, template: replacement, options: options)
        editor.replace(selection, with: newText)
        let delta = (newText as NSString).length - selection.length
        if var current = scope {
            current.length += delta
            scope = current
        }
        editor.textView.selectedRange = NSRange(location: selection.location + (newText as NSString).length, length: 0)
        move(forward: true)
    }

    /// Replaces every match as one undoable edit.
    func replaceAll() {
        guard let editor, let regex = searchNow() else { return }
        let text = editor.document.text
        guard let result = SearchEngine.replaceAll(regex, in: text, range: scope, template: replacement, options: options) else { return }
        editor.replace(result.span, with: result.replacement)
        if var current = scope {
            current.length += (result.replacement as NSString).length - result.span.length
            scope = current
        }
        editor.textView.selectedRange = NSRange(location: result.span.location + (result.replacement as NSString).length, length: 0)
        _ = searchNow()
        currentIndex = nil
        refreshDecorations()
    }
}
