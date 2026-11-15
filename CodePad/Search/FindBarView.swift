import SwiftUI

/// VS Code-style find/replace widget.
struct FindBarView: View {
    @Bindable var find: FindModel
    @FocusState private var focusedField: Field?
    @Environment(\.horizontalSizeClass) private var sizeClass

    private enum Field { case find, replace }

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            Button {
                withAnimation(.easeOut(duration: 0.12)) { find.isReplaceVisible.toggle() }
            } label: {
                Image(systemName: find.isReplaceVisible ? "chevron.down" : "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 18, height: find.isReplaceVisible ? 62 : 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Toggle Replace")

            VStack(spacing: 6) {
                findRow
                if find.isReplaceVisible { replaceRow }
            }
        }
        .padding(6)
        .background(Color(Theme.widgetBackground), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        .frame(maxWidth: sizeClass == .compact ? .infinity : 460)
        .onAppear { focusedField = .find }
        .onChange(of: find.focusRequest) { focusedField = .find }
    }

    private var findRow: some View {
        HStack(spacing: 4) {
            HStack(spacing: 2) {
                TextField("Find", text: $find.query)
                    .accessibilityIdentifier("find.query")
                    .focused($focusedField, equals: .find)
                    .onSubmit { find.findNext(); focusedField = .find }
                    .onKeyPress(.return, phases: .down) { press in
                        press.modifiers.contains(.shift) ? find.findPrevious() : find.findNext()
                        return .handled
                    }
                    .onKeyPress(.escape) {
                        find.hide()
                        return .handled
                    }
                toggle("textformat", isOn: $find.options.matchCase, label: "Match Case", fallbackText: "Aa")
                toggle("text.word.spacing", isOn: $find.options.wholeWord, label: "Match Whole Word", fallbackText: "ab")
                toggle("asterisk", isOn: $find.options.useRegex, label: "Use Regular Expression", fallbackText: ".*")
            }
            .fieldStyle(error: find.errorMessage != nil)

            Text(find.statusText)
                .font(.system(size: 12))
                .foregroundStyle(find.errorMessage != nil || (find.matches.isEmpty && !find.query.isEmpty) ? .red : .secondary)
                .frame(minWidth: 62, alignment: .leading)
                .lineLimit(1)
                .help(find.errorMessage ?? "")
                .accessibilityIdentifier("find.status")

            iconButton("arrow.up", label: "Previous Match") { find.findPrevious() }
                .disabled(find.matches.isEmpty)
            iconButton("arrow.down", label: "Next Match") { find.findNext() }
                .disabled(find.matches.isEmpty)
            iconButton("text.badge.checkmark", label: "Find in Selection", isOn: find.isInSelection) { find.toggleInSelection() }
            iconButton("xmark", label: "Close Find") { find.hide() }
        }
    }

    private var replaceRow: some View {
        HStack(spacing: 4) {
            HStack(spacing: 2) {
                TextField("Replace", text: $find.replacement)
                    .accessibilityIdentifier("find.replacement")
                    .focused($focusedField, equals: .replace)
                    .onSubmit { find.replaceCurrent(); focusedField = .replace }
                    .onKeyPress(.escape) {
                        find.hide()
                        return .handled
                    }
                toggle("textformat.alt", isOn: $find.options.preserveCase, label: "Preserve Case", fallbackText: "AB")
            }
            .fieldStyle(error: false)

            iconButton("arrow.turn.down.right", label: "Replace") { find.replaceCurrent() }
                .disabled(find.matches.isEmpty)
            iconButton("text.insert", label: "Replace All") { find.replaceAll() }
                .disabled(find.matches.isEmpty)
            Spacer(minLength: 0)
        }
    }

    private func toggle(_ symbol: String, isOn: Binding<Bool>, label: String, fallbackText: String? = nil) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Group {
                if let fallbackText {
                    Text(fallbackText).font(.system(size: 12, weight: .semibold, design: .monospaced))
                } else {
                    Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                }
            }
            .frame(width: 24, height: 22)
            .background(isOn.wrappedValue ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(isOn.wrappedValue ? Color.accentColor : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
        .help(label)
    }

    private func iconButton(_ symbol: String, label: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 26, height: 26)
                .background(isOn ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 4))
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
        .help(label)
    }
}

private extension View {
    func fieldStyle(error: Bool) -> some View {
        self
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.system(size: 13, design: .monospaced))
            .padding(.leading, 6)
            .padding(.trailing, 2)
            .frame(height: 28)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(error ? Color.red : Color.primary.opacity(0.15)))
    }
}
