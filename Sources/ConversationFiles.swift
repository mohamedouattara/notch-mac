import SwiftUI

/// Every file of the open conversation, from the 📎 button of the chat header: what you attached (images,
/// documents) and what the agent made (images, visuals and pages it wrote). Open, show in the Finder, or go to the message.
struct ConversationFile: Identifiable {
    enum Origin { case attached, created }
    let id: String
    let origin: Origin
    let name: String
    let symbol: String
    let message: UUID
    var url: URL?
    var document: ChatDocument?

    var isImage: Bool { url.map { ChatImage.isImage($0) } ?? false }

    @MainActor func open() {
        if let document {
            // An attached document is kept as text: shown in Notch's reader from a temporary copy.
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Notch-documents", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let ext = (document.name as NSString).pathExtension.lowercased()
            let name = ["md", "markdown", "txt"].contains(ext) ? document.name : document.name + ".txt"
            let copy = folder.appendingPathComponent(name)
            try? document.text.write(to: copy, atomically: true, encoding: .utf8)
            ArtifactViewer.show(document: copy)
        } else if let url {
            InlineLinks.openLocal(url.path)
        }
    }

    static func all(in messages: [ChatMessage]) -> [ConversationFile] {
        var files: [ConversationFile] = []
        var seen = Set<String>()
        for m in messages {
            let origin: Origin = m.role == .user ? .attached : .created
            for image in m.images ?? [] where seen.insert(image.url.path).inserted {
                files.append(ConversationFile(id: image.url.path, origin: origin, name: image.name, symbol: "photo",
                                              message: m.id, url: image.url))
            }
            if let document = m.document, seen.insert("doc:" + m.id.uuidString).inserted {
                files.append(ConversationFile(id: "doc:" + m.id.uuidString, origin: .attached, name: document.name,
                                              symbol: "doc.text", message: m.id, document: document))
            }
            if m.role == .assistant {
                for url in ArtifactFiles.find(in: m.text) where seen.insert(url.path).inserted {
                    files.append(ConversationFile(id: url.path, origin: .created, name: url.lastPathComponent,
                                                  symbol: url.pathExtension.lowercased() == "svg" ? "chart.xyaxis.line" : "doc.richtext",
                                                  message: m.id, url: url))
                }
            }
        }
        return files
    }
}

struct ConversationFilesPanel: View {
    let files: [ConversationFile]
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            section(L("Attached by you"), files.filter { $0.origin == .attached })
            section(L("Created by the agent"), files.filter { $0.origin == .created })
        }
        .padding(14)
        .frame(width: 380)
    }

    @ViewBuilder private func section(_ title: String, _ items: [ConversationFile]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                ScrollView {
                    VStack(spacing: 4) { ForEach(items) { row($0) } }
                }
                .frame(maxHeight: 220)
            }
        }
    }

    private func row(_ file: ConversationFile) -> some View {
        HStack(spacing: 10) {
            if file.isImage, let url = file.url {
                AttachmentThumbnail(url: url, size: 34)
            } else {
                Image(systemName: file.symbol).font(.system(size: 15)).foregroundStyle(Color.notchSecondary)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.notchSecondary.opacity(0.14)))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
                if let document = file.document {
                    Text(String(format: L("%d characters"), document.text.count)).font(.system(size: 10.5)).foregroundStyle(.secondary)
                } else if let url = file.url, !FileManager.default.fileExists(atPath: url.path) {
                    Text(L("No longer on this Mac")).font(.system(size: 10.5)).foregroundStyle(Color.notchWarning)
                }
            }
            Spacer(minLength: 4)
            if let url = file.url, FileManager.default.fileExists(atPath: url.path) {
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Image(systemName: "folder") }
                    .buttonStyle(.notchIcon).help(L("Show in Finder"))
            }
            Button {
                close()
                NotificationCenter.default.post(name: .notchShowMessage, object: file.message)
            } label: { Image(systemName: "text.bubble") }
                .buttonStyle(.notchIcon).help(L("Go to the message"))
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.ink.opacity(0.05)))
        .contentShape(Rectangle())
        .onTapGesture { file.open() }
        .help(L("Open"))
    }
}
