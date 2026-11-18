import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// "CodePad" in other apps' share sheets: shows what will be added, saves it to the shared inbox
/// and opens CodePad, which opens each item as a new unsaved tab.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        model.onCancel = { [weak self] in
            self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        }
        model.onAdd = { [weak self] in self?.add() }
        model.onDone = { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }

        let host = UIHostingController(rootView: ShareView(model: model))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        Task { await model.load(providers) }
    }

    private func add() {
        do {
            try model.items.forEach(SharedInbox.add)
        } catch {
            model.state = .failed("Couldn't hand the text to CodePad: \(error.localizedDescription)")
            return
        }
        Task {
            if await openCodePad() {
                extensionContext?.completeRequest(returningItems: nil)
            } else {
                model.state = .saved
            }
        }
    }

    /// Share extensions can't open URLs directly; the app object at the end of the responder chain can.
    /// `UIApplication.open` is marked unavailable to extensions at compile time, so it's called by selector.
    private func openCodePad() async -> Bool {
        typealias OpenURL = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, @escaping @convention(block) (Bool) -> Void) -> Void
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication, application.responds(to: selector) {
                let open = unsafeBitCast(application.method(for: selector), to: OpenURL.self)
                return await withCheckedContinuation { continuation in
                    open(application, selector, SharedInbox.openURL as NSURL, NSDictionary()) { continuation.resume(returning: $0) }
                }
            }
            responder = current.next
        }
        return false
    }
}

@Observable
final class ShareModel {
    enum State: Equatable {
        case loading
        case ready
        /// Saved, but CodePad couldn't be opened from here.
        case saved
        case failed(String)
    }

    var state = State.loading
    var items: [SharedInbox.Item] = []
    var onCancel: () -> Void = {}
    var onAdd: () -> Void = {}
    var onDone: () -> Void = {}

    func load(_ providers: [NSItemProvider]) async {
        for provider in providers {
            guard let type = Self.textType(of: provider),
                  let data = try? await provider.loadData(type) else { continue }
            items.append(SharedInbox.Item(name: Self.fileName(for: provider, type: type), data: data))
        }
        state = items.isEmpty ? .failed("There's no text to add. CodePad accepts text and text files.") : .ready
    }

    /// Plain text first; rich text formats would arrive as markup, not what was shared.
    private static func textType(of provider: NSItemProvider) -> UTType? {
        let types = provider.registeredTypeIdentifiers.compactMap(UTType.init)
        let rich: [UTType] = [.rtf, .rtfd, .flatRTFD]
        return types.first { $0.conforms(to: .plainText) }
            ?? types.first { type in type.conforms(to: .text) && !rich.contains { type.conforms(to: $0) } }
    }

    /// The sender's file name, or `nil` for a text snippet (CodePad names it Untitled-N).
    private static func fileName(for provider: NSItemProvider, type: UTType) -> String? {
        guard let name = provider.suggestedName, !name.isEmpty else { return nil }
        if !(name as NSString).pathExtension.isEmpty { return name }
        // Generic text without an extension is a snippet; its suggested name is usually just its first words.
        if [UTType.plainText, .utf8PlainText, .text].contains(type) { return nil }
        return type.preferredFilenameExtension.map { "\(name).\($0)" } ?? name
    }

    func preview(of item: SharedInbox.Item) -> String {
        let text = (try? TextFileIO.decode(item.data.prefix(4000)).text) ?? ""
        return text.split(separator: "\n", omittingEmptySubsequences: false).prefix(12).joined(separator: "\n")
    }
}

private extension NSItemProvider {
    func loadData(_ type: UTType) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            _ = loadDataRepresentation(forTypeIdentifier: type.identifier) { data, error in
                if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
    }
}

private struct ShareView: View {
    let model: ShareModel

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("CodePad")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if model.state == .saved {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done", action: model.onDone)
                        }
                    } else {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel", action: model.onCancel)
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Open", action: model.onAdd)
                                .disabled(model.state != .ready)
                        }
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready:
            List(model.items.indices, id: \.self) { index in
                let item = model.items[index]
                VStack(alignment: .leading, spacing: 6) {
                    Label(item.name ?? "New File", systemImage: "doc.text")
                        .font(.headline)
                    Text(model.preview(of: item))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(12)
                }
                .padding(.vertical, 4)
            }
        case .saved:
            ContentUnavailableView(
                "Added to CodePad",
                systemImage: "checkmark.circle",
                description: Text("It will open as a new tab the next time you open CodePad.")
            )
        case .failed(let message):
            ContentUnavailableView("Can't Add to CodePad", systemImage: "exclamationmark.triangle", description: Text(message))
        }
    }
}
