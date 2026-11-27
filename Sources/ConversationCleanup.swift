import SwiftUI
import AppKit

/// Everything a conversation left on this Mac, listed before it is deleted: history entry, images given and
/// generated, the agent's session trace, and the files the agent changed. Notch's own copies are removed; files
/// outside Notch go to the Trash, and only when the user ticks them.
struct ConversationFootprint {
    struct Item: Identifiable {
        let id = UUID()
        let symbol: String
        let title: String
        let detail: String
        let urls: [URL]
        let bytes: Int64
        /// Outside Notch's folders: moved to the Trash, unticked by default.
        var outside = false
    }

    var items: [Item]
    var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }

    private static let home = FileManager.default.homeDirectoryForCurrentUser

    /// Reads the disk: call it off the main thread.
    static func scan(_ c: SavedConversation) -> ConversationFootprint {
        var items: [Item] = []
        let userImages = c.messages.filter { $0.role == .user }.flatMap { $0.images ?? [] }.map(\.url)
        let generated = c.messages.filter { $0.role == .assistant }.flatMap { $0.images ?? [] }.map(\.url)
        let folder = ChatImage.folder(c.id)
        let allImages = files(in: folder)
        let briefNote = c.handoff == nil ? "" : " · " + L("handoff brief")
        items.append(Item(symbol: "text.bubble", title: L("Messages and history entry"),
                          detail: String(format: L("%d messages"), c.messages.count) + briefNote, urls: [], bytes: 0))
        let givenPaths = Set(userImages.map { $0.resolvingSymlinksInPath().path })
        let given = allImages.filter { givenPaths.contains($0.resolvingSymlinksInPath().path) }
        let made = allImages.filter { !given.contains($0) }
        if !given.isEmpty {
            items.append(Item(symbol: "photo.on.rectangle", title: L("Images you gave"),
                              detail: count(given.count, L("copy"), L("copies")) + " · " + size(given), urls: given, bytes: bytes(given)))
        }
        if !made.isEmpty || !generated.isEmpty {
            items.append(Item(symbol: "wand.and.stars", title: L("Generated images"),
                              detail: count(made.count, L("file"), L("files")) + " · " + size(made), urls: made, bytes: bytes(made)))
        }
        if let session = c.sessionID {
            let agent = AIAgent(rawValue: c.agent) ?? .claudeCode
            let trace = traceFiles(session: session, agent: agent)
            if !trace.isEmpty {
                items.append(Item(symbol: "doc.text.magnifyingglass", title: String(format: L("%@ session trace"), agent.title),
                                  detail: count(trace.count, L("file"), L("files")) + " · " + size(trace), urls: trace, bytes: bytes(trace)))
            }
        }
        // Files the agent changed (Terminal on): inside Notch's workspace they go with the chat, elsewhere they are listed.
        let workspace = CLIRunner.workspace.resolvingSymlinksInPath().path
        let changed = Set(c.messages.flatMap { $0.tools ?? [] }.flatMap(changedPaths))
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .sorted { $0.path < $1.path }
        let inside = changed.filter { $0.resolvingSymlinksInPath().path.hasPrefix(workspace + "/") }
        if !inside.isEmpty {
            items.append(Item(symbol: "folder", title: L("Files created in Notch's workspace"),
                              detail: count(inside.count, L("file"), L("files")) + " · " + size(inside), urls: inside, bytes: bytes(inside)))
        }
        for url in changed where !inside.contains(url) {
            items.append(Item(symbol: "doc.badge.ellipsis", title: url.lastPathComponent,
                              detail: (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath,
                              urls: [url], bytes: bytes([url]), outside: true))
        }
        return ConversationFootprint(items: items)
    }

    /// Session files of the agent: transcript, and for Codex the images it generated in that session.
    static func traceFiles(session: String, agent: AIAgent) -> [URL] {
        var roots: [URL] = []
        if agent == .codex {
            roots = [home.appendingPathComponent(".codex/sessions"), home.appendingPathComponent(".codex/archived_sessions")]
            let images = home.appendingPathComponent(".codex/generated_images").appendingPathComponent(session)
            if FileManager.default.fileExists(atPath: images.path) { roots.append(images) }
        } else {
            let projects = home.appendingPathComponent(".claude/projects")
            roots = ((try? FileManager.default.contentsOfDirectory(atPath: projects.path)) ?? [])
                .filter { $0.contains("Notch-workspace") }.map { projects.appendingPathComponent($0) }
        }
        var found: [URL] = []
        for root in roots {
            if root.lastPathComponent == session { found += files(in: root); continue }
            guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { continue }
            for case let url as URL in e where url.path.contains(session) {
                if (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { found.append(url) }
            }
        }
        return found
    }

    private static func changedPaths(_ trace: ToolTrace) -> [String] {
        for prefix in ["Changed file: ", "Changed files: "] where trace.summary.hasPrefix(prefix) {
            return trace.summary.dropFirst(prefix.count).components(separatedBy: ", ").filter { $0.hasPrefix("/") }
        }
        return []
    }

    private static func files(in folder: URL) -> [URL] {
        guard let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        return e.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }
    }

    private static func bytes(_ urls: [URL]) -> Int64 {
        urls.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
    }

    private static func size(_ urls: [URL]) -> String {
        ByteCountFormatter.string(fromByteCount: bytes(urls), countStyle: .file)
    }

    private static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) " + (n == 1 ? one : many) }
}

/// Confirmation before deleting a conversation: what will go, how much space it frees, and the files outside Notch
/// to tick one by one (sent to the Trash, so they can be restored).
struct DeleteConversationSheet: View {
    let conversation: SavedConversation
    @ObservedObject var chat: ChatSession
    let onClose: () -> Void
    @State private var footprint: ConversationFootprint?
    @State private var trashOutside: Set<URL> = []
    @Environment(\.chatTextSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "trash.fill")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(nsColor: .systemRed))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color(nsColor: .systemRed).opacity(0.15)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(format: L("Delete “%@”?"), conversation.title))
                        .font(.system(size: size, weight: .semibold)).foregroundStyle(.ink).lineLimit(2)
                    Text(L("Everything this conversation left on this Mac is removed. This cannot be undone."))
                        .font(.system(size: max(11, size - 3))).foregroundStyle(.ink.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let footprint {
                let mine = footprint.items.filter { !$0.outside }
                let outside = footprint.items.filter(\.outside)
                VStack(spacing: 0) {
                    ForEach(Array(mine.enumerated()), id: \.element.id) { i, item in
                        if i > 0 { Divider().overlay(.ink.opacity(0.08)) }
                        row(item, ticked: true, toggle: nil)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.inset))
                if !outside.isEmpty {
                    Text(L("Files changed by the agent outside Notch · tick those to move to the Trash"))
                        .font(.system(size: max(10, size - 4), weight: .semibold)).foregroundStyle(.ink.opacity(0.5))
                        .textCase(.uppercase)
                    VStack(spacing: 0) {
                        ForEach(Array(outside.enumerated()), id: \.element.id) { i, item in
                            if i > 0 { Divider().overlay(.ink.opacity(0.08)) }
                            let url = item.urls[0]
                            row(item, ticked: trashOutside.contains(url)) {
                                if trashOutside.contains(url) { trashOutside.remove(url) } else { trashOutside.insert(url) }
                            }
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.inset))
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("Looking for everything this conversation left…")).font(.system(size: max(11, size - 3)))
                        .foregroundStyle(.ink.opacity(0.6))
                }
                .frame(maxWidth: .infinity, minHeight: 60)
            }
            HStack(spacing: 8) {
                if let footprint, footprint.bytes > 0 {
                    Text(String(format: L("Frees %@"), ByteCountFormatter.string(fromByteCount: footprint.bytes, countStyle: .file)))
                        .font(.system(size: max(11, size - 3))).foregroundStyle(.ink.opacity(0.55))
                }
                Spacer()
                Button(L("Cancel"), action: onClose)
                    .keyboardShortcut(.cancelAction)
                Button(L("Delete permanently"), role: .destructive) {
                    chat.deleteSaved(conversation.id, footprint: footprint, trash: Array(trashOutside))
                    onClose()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(Color(nsColor: .systemRed))
                .disabled(footprint == nil)
            }
            .controlSize(.regular)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.islandBackground))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.ink.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
        .frame(maxWidth: 480)
        .task {
            let c = conversation
            footprint = await Task.detached(priority: .userInitiated) { ConversationFootprint.scan(c) }.value
        }
        .accessibilityElement(children: .contain)
    }

    private func row(_ item: ConversationFootprint.Item, ticked: Bool, toggle: (() -> Void)?) -> some View {
        HStack(spacing: 10) {
            if let toggle {
                Button(action: toggle) {
                    Image(systemName: ticked ? "checkmark.square.fill" : "square")
                        .foregroundStyle(ticked ? Color(nsColor: .systemRed) : .ink.opacity(0.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityValue(ticked ? L("Will be moved to the Trash") : L("Kept"))
            }
            Image(systemName: item.symbol).frame(width: 18).foregroundStyle(.ink.opacity(0.65))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: max(12, size - 2), weight: .medium)).foregroundStyle(.ink).lineLimit(1)
                Text(item.detail).font(.system(size: max(10, size - 4))).foregroundStyle(.ink.opacity(0.55)).lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 6)
            if item.outside {
                Button { NSWorkspace.shared.activateFileViewerSelecting(item.urls) } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(.plain).foregroundStyle(.ink.opacity(0.6))
                .help(L("Show in Finder"))
            } else if toggle == nil {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color(nsColor: .systemRed).opacity(0.8))
                    .accessibilityLabel(L("Will be deleted"))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { toggle?() }
    }
}

/// Confirmation before deleting a project: every conversation it groups and what they left on this Mac.
/// "Ungroup only" keeps the conversations and removes the group.
struct DeleteProjectSheet: View {
    let project: String
    @ObservedObject var chat: ChatSession
    let onClose: () -> Void
    @State private var scans: [(SavedConversation, ConversationFootprint)]?
    @State private var trashOutside: Set<URL> = []
    @Environment(\.chatTextSize) private var size

    private var conversations: [SavedConversation] { chat.saved.filter { $0.project == project } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "folder.fill.badge.minus")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(nsColor: .systemRed))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color(nsColor: .systemRed).opacity(0.15)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(format: L("Delete the project “%@”?"), project))
                        .font(.system(size: size, weight: .semibold)).foregroundStyle(.ink).lineLimit(2)
                    Text(String(format: L("Its %d conversations and everything they left on this Mac are removed. This cannot be undone."),
                                conversations.count))
                        .font(.system(size: max(11, size - 3))).foregroundStyle(.ink.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let scans {
                let all = scans.flatMap { $0.1.items }
                let mine = all.filter { !$0.outside }
                let outside = all.filter(\.outside)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(scans.prefix(6).enumerated()), id: \.offset) { i, pair in
                        if i > 0 { Divider().overlay(.ink.opacity(0.08)) }
                        HStack(spacing: 10) {
                            Image(systemName: "bubble.left").frame(width: 18).foregroundStyle(.ink.opacity(0.6))
                            Text(pair.0.title).font(.system(size: max(12, size - 2), weight: .medium)).foregroundStyle(.ink).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(String(format: L("%d messages"), pair.0.messages.count))
                                .font(.system(size: max(10, size - 4))).foregroundStyle(.ink.opacity(0.5))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                    }
                    if scans.count > 6 {
                        Divider().overlay(.ink.opacity(0.08))
                        Text(String(format: L("and %d more"), scans.count - 6))
                            .font(.system(size: max(10, size - 4))).foregroundStyle(.ink.opacity(0.5))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.inset))
                let files = mine.flatMap(\.urls)
                if !files.isEmpty {
                    Label(String(format: L("%d files in Notch (images, agent traces, workspace) · %@"), files.count,
                                 ByteCountFormatter.string(fromByteCount: mine.reduce(0) { $0 + $1.bytes }, countStyle: .file)),
                          systemImage: "doc.on.doc")
                        .font(.system(size: max(11, size - 3))).foregroundStyle(.ink.opacity(0.6))
                }
                if !outside.isEmpty {
                    Text(L("Files changed by the agent outside Notch · tick those to move to the Trash"))
                        .font(.system(size: max(10, size - 4), weight: .semibold)).foregroundStyle(.ink.opacity(0.5))
                        .textCase(.uppercase)
                    VStack(spacing: 0) {
                        ForEach(Array(outside.enumerated()), id: \.element.id) { i, item in
                            if i > 0 { Divider().overlay(.ink.opacity(0.08)) }
                            let url = item.urls[0]
                            Button {
                                if trashOutside.contains(url) { trashOutside.remove(url) } else { trashOutside.insert(url) }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: trashOutside.contains(url) ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(trashOutside.contains(url) ? Color(nsColor: .systemRed) : .ink.opacity(0.5))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.title).font(.system(size: max(12, size - 2), weight: .medium)).foregroundStyle(.ink)
                                        Text(item.detail).font(.system(size: max(10, size - 4))).foregroundStyle(.ink.opacity(0.55))
                                            .lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 12).padding(.vertical, 7).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.inset))
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("Looking for everything these conversations left…")).font(.system(size: max(11, size - 3)))
                        .foregroundStyle(.ink.opacity(0.6))
                }
                .frame(maxWidth: .infinity, minHeight: 60)
            }
            HStack(spacing: 8) {
                Button(L("Ungroup only")) {
                    chat.ungroupProject(project)
                    onClose()
                }
                .help(L("Keep the conversations, remove the project"))
                Spacer()
                Button(L("Cancel"), action: onClose).keyboardShortcut(.cancelAction)
                Button(L("Delete project and chats"), role: .destructive) {
                    chat.deleteProject(project, footprints: Dictionary(uniqueKeysWithValues: (scans ?? []).map { ($0.0.id, $0.1) }),
                                       trash: Array(trashOutside))
                    onClose()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(Color(nsColor: .systemRed))
                .disabled(scans == nil)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.islandBackground))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.ink.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
        .frame(maxWidth: 500)
        .task {
            let list = conversations
            scans = await Task.detached(priority: .userInitiated) { list.map { ($0, ConversationFootprint.scan($0)) } }.value
        }
    }
}
