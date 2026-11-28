import AppKit

/// A screenshot for the chat: macOS's own selection (drag an area, or Space then click a window; Esc cancels),
/// saved to a temporary file and attached to the next message like a dropped image.
enum ScreenCapture {
    static func capture(_ completion: @escaping (URL?) -> Void) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("notch-capture-\(UUID().uuidString).png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-x", "-o", "-t", "png", url.path]   // interactive, no sound, no window shadow
        p.terminationHandler = { _ in
            DispatchQueue.main.async { completion(FileManager.default.fileExists(atPath: url.path) ? url : nil) }
        }
        do { try p.run() } catch { completion(nil) }
    }
}

extension Notification.Name {
    /// The chat asks for a screenshot (composer button).
    static let notchCaptureScreen = Notification.Name("NotchCaptureScreen")
}
