import SwiftUI
import UniformTypeIdentifiers

// "Condividi → ArqPad" da Safari, File, Finder, Foto…: si sceglie la materia e basta. La pagina si crea quando ArqPad si apre.

@MainActor
@Observable
final class ShareModel {
    var title = ""
    var subject: UUID?
    private(set) var files: [URL] = []
    private(set) var item = ShareBox.Item(title: "")
    private(set) var ready = false
    var problem: String?
    let subjects = ShareBox.read().subjects.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    private let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private static let lastKey = "ultimaMateria"

    var canSave: Bool { ready && problem == nil && (!files.isEmpty || item.url != nil || !item.lines.isEmpty) }
    var detail: String {
        if !files.isEmpty { return files.count == 1 ? files[0].lastPathComponent : "\(files.count) file" }
        if let url = item.url { return URL(string: url)?.host() ?? url }
        return item.lines.first?.text ?? ""
    }
    var symbol: String {
        guard let first = files.first else { return item.url == nil ? "text.alignleft" : "safari" }
        let type = UTType(filenameExtension: first.pathExtension)
        return type?.conforms(to: .pdf) == true ? "doc.richtext" : type?.conforms(to: .image) == true ? "photo" : "doc"
    }

    func load(_ input: [NSExtensionItem]) async {
        let last = UserDefaults.standard.string(forKey: Self.lastKey).flatMap(UUID.init(uuidString:))
        subject = subjects.contains { $0.id == last } ? last : nil
        try? FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        for provider in input.flatMap({ $0.attachments ?? [] }) {
            if provider.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier) {
                await loadPage(provider)
            } else if let type = provider.registeredTypeIdentifiers.first(where: { Self.isFile($0) }) {
                await loadFile(provider, type)
            } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                await loadFile(provider, UTType.fileURL.identifier)
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                if let url = await Self.value(provider, .url) as? URL { if url.isFileURL { copy(url) } else if item.url == nil { setPage(url.absoluteString) } }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                if let text = await Self.value(provider, .plainText) as? String, item.lines.isEmpty {
                    item.lines = text.split(whereSeparator: \.isNewline).prefix(1500).map { .init(kind: "text", text: String($0)) }
                }
            }
        }
        if title.isEmpty {
            title = files.first?.deletingPathExtension().lastPathComponent ?? input.first?.attributedContentText?.string
                ?? item.lines.first.map { String($0.text.prefix(60)) } ?? item.url.flatMap { URL(string: $0)?.host() } ?? ""
        }
        ready = true
        if files.isEmpty, item.url == nil, item.lines.isEmpty { problem = "Qui non c'è niente che ArqPad sappia salvare." }
    }

    /// Contenuti che sono un file (PDF, immagini, documenti), non un indirizzo o del testo.
    private static func isFile(_ identifier: String) -> Bool {
        guard let type = UTType(identifier) else { return false }
        return type.conforms(to: .data) && !type.conforms(to: .url) && !type.conforms(to: .plainText) && !type.conforms(to: .propertyList)
    }

    private static func value(_ provider: NSItemProvider, _ type: UTType) async -> Any? {
        await withCheckedContinuation { (done: CheckedContinuation<Any?, Never>) in
            provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { value, _ in
                nonisolated(unsafe) let value: Any? = (value as? Data).flatMap { type == .url ? URL(dataRepresentation: $0, relativeTo: nil) as Any? : String(data: $0, encoding: .utf8) } ?? value
                done.resume(returning: value)
            }
        }
    }

    /// Il file si copia subito, senza tenerlo in memoria: le estensioni ne hanno poca.
    private func loadFile(_ provider: NSItemProvider, _ type: String) async {
        let folder = temporary
        let copied: URL? = await withCheckedContinuation { done in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                guard let url else { done.resume(returning: nil); return }
                let name = provider.suggestedName.map { ($0 as NSString).pathExtension.isEmpty ? $0 + "." + url.pathExtension : $0 } ?? url.lastPathComponent
                let target = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory).appending(path: name.replacingOccurrences(of: "/", with: "-"))
                try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                done.resume(returning: (try? FileManager.default.copyItem(at: url, to: target)) == nil ? nil : target)
            }
        }
        if let copied { files.append(copied) } else if let url = await Self.value(provider, .url) as? URL, url.isFileURL { copy(url) }
    }

    private func copy(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let target = temporary.appending(path: UUID().uuidString, directoryHint: .isDirectory).appending(path: url.lastPathComponent)
        try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? FileManager.default.copyItem(at: url, to: target)) != nil { files.append(target) }
    }

    private func loadPage(_ provider: NSItemProvider) async {
        guard let raw = await Self.value(provider, .propertyList) as? NSDictionary,
              let page = raw[NSExtensionJavaScriptPreprocessingResultsKey] as? [String: Any] else { return }
        setPage(page["url"] as? String ?? "")
        title = page["title"] as? String ?? ""
        item.summary = page["summary"] as? String
        // Un PDF aperto in Safari non ha testo da leggere: resta il collegamento.
        item.lines = (page["lines"] as? String).flatMap { try? JSONDecoder().decode([ShareBox.Item.Line].self, from: Data($0.utf8)) } ?? []
    }

    private func setPage(_ raw: String) {
        guard let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased()) else { return }
        item.url = raw
    }

    func save() -> Bool {
        item.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        item.subject = subject
        UserDefaults.standard.set(subject?.uuidString, forKey: Self.lastKey)
        do { try ShareBox.leave(item, files: files) } catch { problem = "Non è stato possibile salvare: \(error.localizedDescription)"; return false }
        clean()
        return true
    }

    func clean() { try? FileManager.default.removeItem(at: temporary) }
}

struct ShareView: View {
    @Bindable var model: ShareModel
    let close: (Bool) -> Void

    var body: some View {
        #if os(macOS)
        // Il foglio di condivisione del Mac non ha una barra degli strumenti: i due comandi stanno qui.
        VStack(spacing: 0) {
            HStack {
                cancel.keyboardShortcut(.cancelAction)
                Spacer()
                save.keyboardShortcut(.defaultAction)
            }
            .labelStyle(.iconOnly).buttonBorderShape(.circle).controlSize(.large)
            .overlay { Text("Salva in ArqPad").font(.headline) }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 2)
            form
        }
        #else
        NavigationStack {
            form
                .navigationTitle("Salva in ArqPad")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { cancel }
                    ToolbarItem(placement: .confirmationAction) { save }
                }
        }
        #endif
    }

    private var cancel: some View {
        Button("Annulla", systemImage: "xmark") { model.clean(); close(false) }
            .buttonStyle(.glass)
    }

    private var save: some View {
        Button { if model.save() { close(true) } } label: {
            Label { Text("Salva") } icon: { check }
        }
        .buttonStyle(.glassProminent).tint(ShareLook.accent)
        .disabled(!model.canSave)
    }

    /// La spunta scura sul giallo, come "Fine" nell'app. Su iPad la barra ricolora i simboli: serve un'immagine già colorata.
    private var check: some View {
        #if os(macOS)
        Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(model.canSave ? ShareLook.onAccent : .secondary)
        #else
        Image(uiImage: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))?
            .withTintColor(model.canSave ? UIColor(ShareLook.onAccent) : .tertiaryLabel, renderingMode: .alwaysOriginal) ?? UIImage())
        #endif
    }

    private var form: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        TextField("Titolo", text: $model.title, prompt: Text("Titolo")).labelsHidden().textFieldStyle(.plain)
                            .font(.title3.bold())
                        Label(model.detail, systemImage: model.symbol).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            .labelStyle(CloseLabel())
                    }
                    if !model.ready { ProgressView().controlSize(.small) }
                }
                .padding(.vertical, 2)
            }
            Section {
                row("Nessuna", nil)
                ForEach(model.subjects) { row($0.name.isEmpty ? "Senza nome" : $0.name, $0) }
            } header: {
                Text("Materia")
            } footer: {
                if let problem = model.problem { Text(problem).foregroundStyle(.red) } else {
                    Text(model.subjects.isEmpty ? "Le materie compaiono qui dopo aver aperto ArqPad." : "La pagina compare quando apri ArqPad.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func row(_ name: String, _ subject: ShareBox.Subject?) -> some View {
        let isOn = model.subject == subject?.id
        return Button { model.subject = subject?.id } label: {
            HStack(spacing: 12) {
                Image(systemName: subject == nil ? "tray" : ShareLook.subject).fontWeight(.semibold)
                    .foregroundStyle(subject?.tint ?? .secondary).frame(width: 26)
                Text(name).foregroundStyle(.primary)
                Spacer(minLength: 8)
                if isOn { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.primary) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Icona e testo vicini, come nelle righe di Note.
private struct CloseLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon; configuration.title }
    }
}

#if os(macOS)
import AppKit
typealias ShareController = NSViewController
#else
import UIKit
typealias ShareController = UIViewController
#endif

@objc(ShareViewController)
final class ShareViewController: ShareController {
    private let model = ShareModel()

    private var root: ShareView {
        ShareView(model: model) { [weak self] saved in
            if saved { self?.extensionContext?.completeRequest(returningItems: nil) } else { self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled)) }
        }
    }

    #if os(macOS)
    override func loadView() {
        view = NSHostingView(rootView: root)
        preferredContentSize = NSSize(width: 420, height: 440)
        view.frame.size = preferredContentSize
    }
    #endif

    override func viewDidLoad() {
        super.viewDidLoad()
        #if os(iOS)
        let host = UIHostingController(rootView: root)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        #endif
        let input = (extensionContext?.inputItems ?? []).compactMap { $0 as? NSExtensionItem }
        Task { await model.load(input) }
    }
}
