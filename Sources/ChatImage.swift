import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ChatImage: Codable, Identifiable, Equatable {
    let conversation: UUID
    let turn: UUID
    let name: String
    var id: URL { url }
    var url: URL { Self.folder(conversation).appendingPathComponent(turn.uuidString).appendingPathComponent(name) }

    private static let types = Set(["png", "jpg", "jpeg", "gif", "webp", "heic"])

    static func folder(_ conversation: UUID) -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Notch/chat-images", isDirectory: true)
            .appendingPathComponent(conversation.uuidString, isDirectory: true)
    }

    static func prepare(_ conversation: UUID, turn: UUID) throws -> URL {
        let folder = folder(conversation).appendingPathComponent(turn.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return folder
    }

    /// Image given by the user for analysis (drop, file picker): copied into the conversation as a JPEG,
    /// at most 1,568 px on its longest side (what the models read at full detail; smaller payload, any input format).
    static func importForAnalysis(_ source: URL, conversation: UUID, turn: UUID, index: Int) throws -> Self {
        guard let input = CGImageSourceCreateWithURL(source as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(input, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 1568,
              ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
        let folder = try prepare(conversation, turn: turn)
        let base = source.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "/", with: "-")
        let name = String(format: "%02d-%@.jpg", index, String(base.prefix(60)))
        let url = folder.appendingPathComponent(name)
        guard let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
        return .init(conversation: conversation, turn: turn, name: name)
    }

    /// True for files the chat sends as images rather than as text.
    static func isImage(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .image)
            ?? UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }

    static func remove(_ conversation: UUID, turn: UUID? = nil) {
        let root = folder(conversation)
        let url = turn.map { root.appendingPathComponent($0.uuidString) } ?? root
        try? FileManager.default.removeItem(at: url)
    }

    private static let request = #/\b(?:en gif|as a gif|gif (?:anime|animated|en boucle)|animated gif)\b|\b(?:gener|cre|dessin|fabriqu|generat|creat|draw|mak)\w*\b[^\n]{0,65}\b(?:images?|gifs?|illustrations?|photos?|logos?)\b/#
    private static let capabilityQuestion = #/^\s*(?:peu\w*[- ]tu|pouvez[- ]vous|can you|are you able to)\s+\w+\s+(?:une?|an?)\s+(?:image|gif|illustration|photo|logo)s?\s*[?.!]*\s*$/#

    static func requested(by text: String) -> Bool {
        let normalized = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return normalized.firstMatch(of: request) != nil && normalized.firstMatch(of: capabilityQuestion) == nil
    }

    /// Accept only freshly produced images in this turn's folder, with bounded decode cost.
    static func find(in folder: URL, conversation: UUID, turn: UUID) -> [Self] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
                                                                       options: .skipsHiddenFiles) else { return [] }
        return urls.sorted { $0.lastPathComponent < $1.lastPathComponent }.lazy.filter { url in
            guard types.contains(url.pathExtension.lowercased()), let meta = try? url.resourceValues(forKeys: keys),
                  meta.isRegularFile == true, meta.isSymbolicLink != true, let bytes = meta.fileSize,
                  (1...32_000_000).contains(bytes),
                  let image = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let info = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
                  let width = info[kCGImagePropertyPixelWidth] as? Int, (1...8_192).contains(width),
                  let height = info[kCGImagePropertyPixelHeight] as? Int, (1...8_192).contains(height) else { return false }
            return width * height * max(1, CGImageSourceGetCount(image)) <= 160_000_000
        }.prefix(4).map { .init(conversation: conversation, turn: turn, name: $0.lastPathComponent) }
    }
}
