import SwiftUI
import CryptoKit

/// A visual kept aside to see again: a chart, diagram, page or image from an answer.
/// It holds a copy of the visual's code, so it stays as it was when pinned.
struct ChatPin: Codable, Identifiable, Equatable {
    var id = UUID()
    var conversation: UUID
    var message: UUID
    /// `ArtifactKind` raw value, or "image".
    var kind: String
    var code: String?
    var image: String?
    var title: String
    var date = Date()
    /// Identity of the visual inside its conversation (pinning it again removes the pin).
    var key: String

    var artifactKind: ArtifactKind? { ArtifactKind(rawValue: kind) }
    var imageURL: URL? { image.map { URL(fileURLWithPath: $0) } }
    var symbol: String { artifactKind?.symbol ?? "photo" }

    /// Full size in Notch's viewer.
    @MainActor func open() {
        if let k = artifactKind, let code { ArtifactViewer.show(kind: k, code: code, title: title) }
        else if let url = imageURL { ArtifactViewer.show(image: url) }
    }
}

/// The message a view belongs to, for the pin buttons of its visuals.
struct MessageContext: Equatable {
    let conversation: UUID
    let message: UUID
    let text: String
}

private struct MessageContextKey: EnvironmentKey { static let defaultValue: MessageContext? = nil }
extension EnvironmentValues {
    var messageContext: MessageContext? {
        get { self[MessageContextKey.self] }
        set { self[MessageContextKey.self] = newValue }
    }
}

extension Notification.Name {
    /// Scrolls the chat to a message (object: its UUID) and highlights it briefly.
    static let notchShowMessage = Notification.Name("notchShowMessage")
}

/// Pins of every conversation, saved in Notch's database. Deleting a conversation deletes its pins.
@MainActor
final class ChatPins: ObservableObject {
    static let shared = ChatPins()
    @Published private(set) var pins: [ChatPin] = []

    private static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Notch/pins.json")
    }

    private init() {
        if NotchStore.shared.available { pins = NotchStore.shared.loadPins() }
        else if let data = try? Data(contentsOf: Self.file), let saved = try? JSONDecoder().decode([ChatPin].self, from: data) {
            pins = saved
        }
    }

    func pins(in conversation: UUID) -> [ChatPin] { pins.filter { $0.conversation == conversation } }
    func isPinned(_ key: String, in conversation: UUID) -> Bool { pins.contains { $0.key == key && $0.conversation == conversation } }

    static func key(code: String) -> String {
        SHA256.hash(data: Data(code.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    func toggle(kind: ArtifactKind, code: String, context: MessageContext, name: String?) {
        let key = Self.key(code: code)
        if isPinned(key, in: context.conversation) { return unpin(key, in: context.conversation) }
        add(ChatPin(conversation: context.conversation, message: context.message, kind: kind.rawValue, code: code,
                    title: name ?? Self.title(kind: kind, code: code, text: context.text), key: key))
    }

    func toggle(image: URL, context: MessageContext) {
        let key = image.path
        if isPinned(key, in: context.conversation) { return unpin(key, in: context.conversation) }
        add(ChatPin(conversation: context.conversation, message: context.message, kind: "image", image: image.path,
                    title: Self.heading(context.text) ?? image.deletingPathExtension().lastPathComponent, key: key))
    }

    func rename(_ id: UUID, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = pins.firstIndex(where: { $0.id == id }) else { return }
        pins[i].title = t
        save()
    }

    func remove(_ id: UUID) { pins.removeAll { $0.id == id }; save() }

    func removeAll(in conversation: UUID) {
        guard pins.contains(where: { $0.conversation == conversation }) else { return }
        pins.removeAll { $0.conversation == conversation }
        save()
    }

    private func unpin(_ key: String, in conversation: UUID) {
        pins.removeAll { $0.key == key && $0.conversation == conversation }
        save()
    }

    private func add(_ pin: ChatPin) {
        pins.insert(pin, at: 0)
        save()
    }

    private func save() {
        if NotchStore.shared.available { return NotchStore.shared.savePins(pins) }
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(pins).write(to: Self.file, options: .atomic)
    }

    /// The visual's own title (chart title, SVG or page title, Mermaid title), else the heading or first line of the
    /// answer, else its kind.
    static func title(kind: ArtifactKind, code: String, text: String) -> String {
        let patterns: [Regex<(Substring, Substring)>] = [
            #/"title"\s*:\s*\{[^}]*?"text"\s*:\s*"([^"]+)"/#, #/"title"\s*:\s*"([^"]+)"/#,
            #/<title[^>]*>\s*([^<]+?)\s*</title>/#, #/(?m)^\s*title:?\s+(.+)$/#,
        ]
        for pattern in patterns {
            if let m = code.firstMatch(of: pattern) {
                let t = String(m.1).trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { return String(t.prefix(80)) }
            }
        }
        return heading(text) ?? kind.title
    }

    static func heading(_ text: String) -> String? {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("```") }
        let line = lines.first { $0.hasPrefix("#") } ?? lines.first
        guard let line else { return nil }
        let clean = line.drop { $0 == "#" || $0 == " " }.replacingOccurrences(of: "**", with: "")
        return clean.isEmpty ? nil : String(clean.prefix(70))
    }
}

/// The pin button of a visual (a toggle).
struct PinButton: View {
    let pinned: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: pinned ? "pin.fill" : "pin")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(pinned ? Color.notchAccent : .ink.opacity(0.8))
                .frame(width: 24, height: 22)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.notchIcon)
        .help(pinned ? L("Unpin") : L("Pin to see it again later"))
        .accessibilityLabel(pinned ? L("Unpin") : L("Pin"))
    }
}

/// The pins of a conversation, from the 📌 button of the chat header.
struct PinsPanel: View {
    let conversation: UUID
    let close: () -> Void
    @ObservedObject private var store = ChatPins.shared
    @State private var renaming: UUID?
    @State private var renameText = ""
    @FocusState private var renameFocused: Bool

    var body: some View {
        let pins = store.pins(in: conversation)
        VStack(alignment: .leading, spacing: 8) {
            Label(L("Pinned in this conversation"), systemImage: "pin.fill")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            if pins.isEmpty {
                Text(L("Pin a chart, a diagram or an image with its 📌 button to find it here."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(pins) { pin in row(pin) }
                }
            }
            .frame(maxHeight: 360)
        }
        .padding(14)
        .frame(width: 380)
    }

    private func row(_ pin: ChatPin) -> some View {
        HStack(spacing: 10) {
            PinThumbnail(pin: pin, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                if renaming == pin.id {
                    TextField("", text: $renameText).textFieldStyle(.roundedBorder).focused($renameFocused)
                        .onSubmit { store.rename(pin.id, to: renameText); renaming = nil }
                        .onExitCommand { renaming = nil }
                } else {
                    Text(pin.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(2)
                        .onTapGesture(count: 2) { startRename(pin) }
                }
                Text(pin.date, format: .relative(presentation: .named))
                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button { pin.open() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                .buttonStyle(.notchIcon).help(L("Open full size"))
            Button {
                close()
                NotificationCenter.default.post(name: .notchShowMessage, object: pin.message)
            } label: { Image(systemName: "text.bubble") }
                .buttonStyle(.notchIcon).help(L("Go to the message"))
            Menu {
                Button(L("Rename")) { startRename(pin) }
                Button(L("Unpin"), role: .destructive) { store.remove(pin.id) }
            } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.ink.opacity(0.05)))
        .contentShape(Rectangle())
        .onTapGesture { pin.open() }
    }

    private func startRename(_ pin: ChatPin) {
        renameText = pin.title
        renaming = pin.id
        renameFocused = true
    }
}

/// A pin's preview: the image itself, or the visual's kind (a chart is drawn only when opened, to stay light).
struct PinThumbnail: View {
    let pin: ChatPin
    let size: CGFloat

    var body: some View {
        if let url = pin.imageURL {
            AttachmentThumbnail(url: url, size: size)
        } else {
            Image(systemName: pin.symbol)
                .font(.system(size: size * 0.4, weight: .medium))
                .foregroundStyle(Color.notchSecondary)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.notchSecondary.opacity(0.14)))
        }
    }
}

/// On the chats' home: the pins of every saved conversation, a click away.
struct PinnedStrip: View {
    @ObservedObject var chat: ChatSession
    @ObservedObject private var store = ChatPins.shared

    var body: some View {
        let saved = Dictionary(uniqueKeysWithValues: chat.saved.map { ($0.id, $0) })
        let pins = store.pins.filter { saved[$0.conversation] != nil }
        if !pins.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label(L("Pinned"), systemImage: "pin.fill")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pins.prefix(20)) { pin in
                            Button { pin.open() } label: {
                                HStack(spacing: 8) {
                                    PinThumbnail(pin: pin, size: 30)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(pin.title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                                        Text(saved[pin.conversation]?.title ?? "").font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    .frame(maxWidth: 160, alignment: .leading)
                                }
                                .padding(6)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.ink.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                            .help(L("Open full size"))
                            .contextMenu {
                                Button(L("Go to the conversation")) {
                                    guard let c = saved[pin.conversation] else { return }
                                    chat.resume(c)
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                        NotificationCenter.default.post(name: .notchShowMessage, object: pin.message)
                                    }
                                }
                                Button(L("Unpin"), role: .destructive) { store.remove(pin.id) }
                            }
                        }
                    }
                }
            }
        }
    }
}
