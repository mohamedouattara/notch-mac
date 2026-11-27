import AppKit
import ImageIO
import UniformTypeIdentifiers

struct ChatImage: Codable, Identifiable, Equatable {
    let conversation: UUID
    let turn: UUID
    let name: String
    var id: URL { url }
    var url: URL { Self.folder(conversation).appendingPathComponent(turn.uuidString).appendingPathComponent(name) }

    private static let types = Set(["png", "jpg", "jpeg", "gif", "webp", "heic", "svg"])
    /// SVG files above this size are not rendered (NSImage parses the whole document).
    static let maxSVGBytes = 2_000_000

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
        guard let image = thumbnail(source, maxPixel: 1568, opaque: true) else { throw CocoaError(.fileReadCorruptFile) }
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

    static func isSVG(_ url: URL) -> Bool { url.pathExtension.lowercased() == "svg" }

    /// Vector image rendered by AppKit (native SVG support since macOS 14), size-bounded.
    static func svg(_ url: URL) -> NSImage? {
        guard let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, (1...maxSVGBytes).contains(bytes),
              let data = try? Data(contentsOf: url) else { return nil }
        return svg(data)
    }

    static func svg(_ data: Data) -> NSImage? {
        guard data.count <= maxSVGBytes, let image = NSImage(data: data),
              image.size.width >= 1, image.size.height >= 1 else { return nil }
        return image
    }

    /// Bitmap of any supported image, SVG included, at most `maxPixel` on its longest side.
    /// `opaque` paints transparent areas white (JPEG has no alpha; SVG drawings assume a white page).
    static func thumbnail(_ url: URL, maxPixel: Int, opaque: Bool = false) -> CGImage? {
        if isSVG(url) { return svg(url).flatMap { rasterize($0, maxPixel: maxPixel, opaque: opaque) } }
        guard let input = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(input, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary)
    }

    /// Draws a vector image into a bitmap (SwiftUI and NSImageView do not scale SVG content reliably).
    static func rasterize(_ image: NSImage, maxPixel: Int, opaque: Bool) -> CGImage? {
        let scale = CGFloat(maxPixel) / max(image.size.width, image.size.height)
        let width = max(1, Int(image.size.width * scale)), height = max(1, Int(image.size.height * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        if opaque { context.setFillColor(.white); context.fill(rect) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: rect)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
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

    /// Image creation goes to Codex (ChatGPT's image generation), whatever agent is selected.
    /// Matches "créer une image…", "image pour illustrer", "illustre ce concept", "un SVG de…", "draw me…".
    private static let request = #/\b(?:en gif|as a gif|gif (?:anime|animated|en boucle)|animated gif)\b|\b(?:gener|cre|dessin|fabriqu|produi|fais|faites|generat|creat|draw|mak|render)\w*\b[^\n]{0,65}\b(?:images?|gifs?|illustrations?|photos?|logos?|svgs?|icones?|icons?|affiches?|posters?|dessins?|drawings?|pictures?|visuels?|visuals?)\b|\billustr(?:e|er|ez|ate|ates)\b|\b(?:dessine|draw me)\b|^\s*(?:(?:une?|an?|the|l'|la)\s+)?(?:images?|illustrations?|dessins?|svg|pictures?|drawings?|visuels?|visuals?)\b\s+(?:pour|de|d'|du|des|qui|sur|avec|of|for|to|showing|about|with)\b/#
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
            if isSVG(url) {
                guard let meta = try? url.resourceValues(forKeys: keys), meta.isRegularFile == true,
                      meta.isSymbolicLink != true else { return false }
                return svg(url) != nil
            }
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
