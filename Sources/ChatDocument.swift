import Foundation
import PDFKit

struct ChatDocument: Codable, Equatable {
    let name: String
    let text: String

    enum ReadError: Error { case unsupported, tooLarge, noText }

    static func read(_ url: URL) throws -> Self {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else { throw ReadError.unsupported }
        guard let bytes = values.fileSize, bytes <= 20_000_000 else { throw ReadError.tooLarge }
        let content: String
        if url.pathExtension.lowercased() == "pdf" {
            guard let pdf = PDFDocument(url: url), !pdf.isLocked else { throw ReadError.unsupported }
            var pages: [String] = []
            var remaining = 120_000
            for index in 0..<pdf.pageCount {
                guard let page = pdf.page(at: index)?.string else { continue }
                remaining -= page.utf8.count
                guard remaining >= 0 else { throw ReadError.tooLarge }
                pages.append(page)
            }
            content = pages.joined(separator: "\n\n")
        } else {
            guard bytes <= 240_000 else { throw ReadError.tooLarge }
            let data = try Data(contentsOf: url)
            if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
                guard let decoded = String(data: data, encoding: .utf16) else { throw ReadError.unsupported }
                content = decoded
            } else {
                guard let decoded = String(data: data, encoding: .utf8), !decoded.contains("\0") else {
                    throw ReadError.unsupported
                }
                content = decoded
            }
        }
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ReadError.noText }
        guard content.utf8.count <= 120_000 else { throw ReadError.tooLarge }
        return .init(name: url.lastPathComponent, text: content)
    }
}
