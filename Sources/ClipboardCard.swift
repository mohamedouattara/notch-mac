import SwiftUI
import AppKit

/// What you just copied, ready to use: read when the island or the chat opens (no polling), hidden once used or
/// dismissed until something new is copied.
@MainActor
final class ClipboardWatcher: ObservableObject {
    static let shared = ClipboardWatcher()
    @Published private(set) var text: String?
    /// An image copied (screenshot to the clipboard, image copied from a page), saved as a PNG for the agents.
    @Published private(set) var imageURL: URL?
    var hasContent: Bool { text != nil || imageURL != nil }
    private var seenCount = -1
    private var dismissedCount = -1

    /// The last screenshot saved by ⌘⇧3/4/5 (a file, not the clipboard) and when: ⌘V in Notch pastes it when it is
    /// more recent than the last copy, as Claude and ChatGPT do with a copied screenshot.
    private(set) var screenshot: (url: URL, at: Date)?
    private var lastCopy = Date.distantPast

    var recentScreenshot: URL? {
        guard let shot = screenshot, shot.at > lastCopy, Date().timeIntervalSince(shot.at) < 180,
              FileManager.default.fileExists(atPath: shot.url.path) else { return nil }
        return shot.url
    }

    /// A screenshot was just saved: offered like a copied image.
    func noteScreenshot(_ url: URL) {
        screenshot = (url, Date())
        text = nil
        imageURL = url
    }

    func refresh() {
        let board = NSPasteboard.general
        guard board.changeCount != seenCount else { return }
        if seenCount != -1 { lastCopy = Date() }
        seenCount = board.changeCount
        let value = board.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines)
        // Passwords and one-time codes: password managers mark them concealed or transient; never shown.
        let types = Set(board.types?.map(\.rawValue) ?? [])
        let secret = types.contains("org.nspasteboard.ConcealedType") || types.contains("org.nspasteboard.TransientType")
        text = board.changeCount == dismissedCount || secret || value?.isEmpty != false ? nil : value
        imageURL = text == nil && !secret && board.changeCount != dismissedCount ? Self.saveImage(from: board) : nil
    }

    /// The clipboard's image as a PNG in the temporary folder (nil when it holds no image). Files copied in the
    /// Finder are left out: they are files, not pictures to analyze.
    static func saveImage(from board: NSPasteboard) -> URL? {
        guard board.availableType(from: [.fileURL]) == nil,
              board.availableType(from: [.png, .tiff]) != nil,
              let image = NSImage(pasteboard: board), let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("notch-clipboard-\(board.changeCount).png")
        if !FileManager.default.fileExists(atPath: url.path) { try? png.write(to: url, options: .atomic) }
        return url
    }

    /// A copy simulated by the bus (tests): shown as if it came from the clipboard, which is not touched.
    func simulate(_ value: String) { text = value; imageURL = nil }

    /// Tests: an image as if it had been copied.
    func simulateImage(_ url: URL) { text = nil; imageURL = url }

    /// Hidden until the clipboard changes.
    func dismiss() {
        dismissedCount = NSPasteboard.general.changeCount
        text = nil
        imageURL = nil
    }
}

/// Settings of the proposal shown when text is copied.
enum ClipboardOffer {
    static let enabledKey = "clipboardOffer"
    static let secondsKey = "clipboardOfferSeconds"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var seconds: Double { UserDefaults.standard.object(forKey: secondsKey) as? Double ?? 10 }
}

/// What Notch offers for a copied image.
enum ImageAction: String, CaseIterable, Identifiable {
    case describe, extractText, explain, debug
    var id: String { rawValue }
    var title: String {
        switch self {
        case .describe: L("Describe")
        case .extractText: L("Extract the text")
        case .explain: L("Explain")
        case .debug: L("Debug")
        }
    }
    var symbol: String {
        switch self {
        case .describe: "eye"
        case .extractText: "text.viewfinder"
        case .explain: "lightbulb"
        case .debug: "ladybug"
        }
    }
    /// The message sent with the image.
    var prompt: String {
        switch self {
        case .describe: L("Describe this image: what it shows and the important details.")
        case .extractText: L("Extract all the text visible in this image, as it is, keeping its layout (tables as Markdown tables).")
        case .explain: L("Explain what this image shows (chart, diagram, interface, document) in plain words, and what to take away from it.")
        case .debug: L("This screenshot shows an error or a problem. Find it, explain the likely cause, then the concrete fix.")
        }
    }
}

/// The clipboard card: a preview of the copied text and one-click actions (summarize, translate, rephrase, explain,
/// and in the chat, ask about it).
struct ClipboardCard: View {
    @ObservedObject var clipboard = ClipboardWatcher.shared
    let onAction: (AIAction) -> Void
    var onAsk: (() -> Void)? = nil
    /// A copied image: the action, with the image file.
    var onImageAction: ((ImageAction, URL) -> Void)? = nil
    var compact = false

    var body: some View {
        if let url = clipboard.imageURL, let onImageAction {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    AttachmentThumbnail(url: url, size: compact ? 34 : 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Image in your clipboard")).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.ink.opacity(0.5))
                        Text(L("Ask about it, or pick an action")).font(.system(size: 12)).foregroundStyle(.ink.opacity(0.85))
                    }
                    Spacer(minLength: 4)
                    Button { withAnimation(.easeOut(duration: 0.2)) { clipboard.dismiss() } } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    }
                    .buttonStyle(.notch).foregroundStyle(.ink.opacity(0.45)).help(L("Hide until the next copy"))
                }
                ViewThatFits(in: .horizontal) {
                    imageChips(url, labels: true, onImageAction)
                    imageChips(url, labels: false, onImageAction)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.notchAccent.opacity(0.09)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.notchAccent.opacity(0.22), lineWidth: 1))
            .transition(.move(edge: .top).combined(with: .opacity))
        } else if let text = clipboard.text {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "doc.on.clipboard.fill").foregroundStyle(Color.notchAccent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("In your clipboard")).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.ink.opacity(0.5))
                        Text(text.replacingOccurrences(of: "\n", with: " "))
                            .font(.system(size: 12)).foregroundStyle(.ink.opacity(0.85)).lineLimit(compact ? 1 : 2)
                    }
                    Spacer(minLength: 4)
                    Text(String(format: L("%d characters"), text.count)).font(.system(size: 10)).foregroundStyle(.ink.opacity(0.4))
                    Button { withAnimation(.easeOut(duration: 0.2)) { clipboard.dismiss() } } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    }
                    .buttonStyle(.notch).foregroundStyle(.ink.opacity(0.45)).help(L("Hide until the next copy"))
                }
                // Every action visible: labels when they fit, icons only otherwise (names in the tooltips).
                ViewThatFits(in: .horizontal) {
                    chips(labels: true)
                    chips(labels: false)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.notchAccent.opacity(0.09)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.notchAccent.opacity(0.22), lineWidth: 1))
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func imageChips(_ url: URL, labels: Bool, _ run: @escaping (ImageAction, URL) -> Void) -> some View {
        HStack(spacing: 5) {
            if let onAsk { chip(L("Ask about it"), "text.bubble", prominent: true, labels: labels, action: onAsk) }
            ForEach(ImageAction.allCases) { action in chip(action.title, action.symbol, labels: labels) { run(action, url) } }
        }
        .fixedSize()
    }

    private func chips(labels: Bool) -> some View {
        HStack(spacing: 5) {
            if let onAsk { chip(L("Ask about it"), "text.bubble", prominent: true, labels: labels, action: onAsk) }
            ForEach(AIAction.allCases) { action in chip(action.title, action.symbol, labels: labels) { onAction(action) } }
        }
        .fixedSize()
    }

    private func chip(_ title: String, _ symbol: String, prominent: Bool = false, labels: Bool = true,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if labels { Label(title, systemImage: symbol) } else { Image(systemName: symbol) }
            }
            .font(.system(size: 11, weight: .semibold)).lineLimit(1)
                .padding(.horizontal, labels ? 8 : 9).padding(.vertical, 5)
                .foregroundStyle(prominent ? Color.white : .ink.opacity(0.85))
                .background(Capsule().fill(prominent ? Color.notchAccent : .ink.opacity(0.08)))
        }
        .buttonStyle(.notch)
        .help(title)
    }
}

/// Watches the folder where macOS saves screenshots (its setting, else the Desktop), on file system events only.
@MainActor
final class ScreenshotWatcher {
    static let shared = ScreenshotWatcher()
    var onScreenshot: ((URL) -> Void)?
    private var stream: FSEventStreamRef?

    static var folders: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let configured = (UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"))
            .map { ($0 as NSString).expandingTildeInPath }
        return Array(Set([configured ?? home + "/Desktop", home + "/Desktop/Screenshots"]))
            .filter { FileManager.default.fileExists(atPath: $0) }
    }

    /// "Screenshot 2026-11-28 at 17.20.11.png", "Capture d’écran 2026-11-28 à 17.20.11.png", "Screen Shot …".
    nonisolated static func isScreenshot(_ name: String) -> Bool {
        let lower = name.lowercased()
        guard !lower.hasPrefix("."), lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".heic") else { return false }
        return lower.hasPrefix("screenshot") || lower.hasPrefix("screen shot") || lower.hasPrefix("capture d")
    }

    func start() {
        guard stream == nil, !Self.folders.isEmpty else { return }
        var context = FSEventStreamContext()
        let callback: FSEventStreamCallback = { _, _, count, paths, _, _ in
            let list = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            guard let path = list.prefix(count).last(where: { ScreenshotWatcher.isScreenshot(($0 as NSString).lastPathComponent) }),
                  let created = (try? FileManager.default.attributesOfItem(atPath: path))?[.creationDate] as? Date,
                  Date().timeIntervalSince(created) < 30 else { return }
            DispatchQueue.main.async { ScreenshotWatcher.shared.onScreenshot?(URL(fileURLWithPath: path)) }
        }
        guard let s = FSEventStreamCreate(nil, callback, &context, Self.folders as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5,
                                          UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes)) else { return }
        FSEventStreamSetDispatchQueue(s, DispatchQueue.main)
        FSEventStreamStart(s)
        stream = s
    }
}
