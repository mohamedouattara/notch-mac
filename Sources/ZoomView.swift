import SwiftUI
import WebKit

/// Zoom of a viewer (image or visual): pinch, ⌘-scroll, ⌘+ ⌘− ⌘0, double-click, and the toolbar's buttons.
/// The view behind it (a scroll view or a web view) holds the real magnification; this follows it for the display.
@MainActor
final class ZoomController: ObservableObject {
    @Published private(set) var level: CGFloat = 1
    static let range: ClosedRange<CGFloat> = 0.1...10

    fileprivate weak var scroll: NSScrollView?
    fileprivate weak var web: WKWebView?
    /// Magnification that shows the whole image in the window.
    fileprivate var fitLevel: CGFloat = 1

    func zoomIn() { set(level * 1.25) }
    func zoomOut() { set(level / 1.25) }
    func actualSize() { set(1) }
    func fit() {
        if let scroll { scroll.animator().magnification = fitLevel; level = fitLevel; center() }
        else { set(1) }
    }

    func set(_ value: CGFloat, at point: NSPoint? = nil) {
        let v = min(max(value, Self.range.lowerBound), Self.range.upperBound)
        if let scroll {
            let center = point ?? NSPoint(x: scroll.documentVisibleRect.midX, y: scroll.documentVisibleRect.midY)
            scroll.setMagnification(v, centeredAt: center)
        } else if let web {
            web.pageZoom = v
        }
        level = v
    }

    fileprivate func follow(_ value: CGFloat) { if abs(level - value) > 0.001 { level = value } }

    fileprivate func center() {
        guard let scroll, let doc = scroll.documentView else { return }
        let visible = scroll.contentView.bounds.size
        let origin = NSPoint(x: max(0, (doc.frame.width - visible.width) / 2), y: max(0, (doc.frame.height - visible.height) / 2))
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}

/// The toolbar's zoom controls: − level + and Fit.
struct ZoomControls: View {
    @ObservedObject var zoom: ZoomController
    var canFit = true

    var body: some View {
        HStack(spacing: 2) {
            Button(action: zoom.zoomOut) { Image(systemName: "minus.magnifyingglass") }
                .keyboardShortcut("-", modifiers: .command).help(L("Zoom out (⌘−)"))
            Button(action: zoom.actualSize) {
                Text("\(Int((zoom.level * 100).rounded())) %").monospacedDigit().frame(minWidth: 46)
            }
            .keyboardShortcut("0", modifiers: .command).help(L("Actual size (⌘0)"))
            Button(action: zoom.zoomIn) { Image(systemName: "plus.magnifyingglass") }
                .keyboardShortcut("=", modifiers: .command).help(L("Zoom in (⌘+)"))
            if canFit {
                Button(action: zoom.fit) { Image(systemName: "arrow.up.left.and.down.right.magnifyingglass") }
                    .keyboardShortcut("9", modifiers: .command).help(L("Fit to the window (⌘9)"))
            }
        }
        .buttonStyle(.notch)
    }
}

/// An image you can zoom (pinch, ⌘-scroll, double-click) and move (drag, scroll), with scroll bars when larger
/// than the window. Opens fitted to the window.
struct ZoomableImage: NSViewRepresentable {
    let image: NSImage
    let zoom: ZoomController

    func makeCoordinator() -> Coordinator { Coordinator(zoom: zoom) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = CenteringScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.allowsMagnification = true
        scroll.minMagnification = ZoomController.range.lowerBound
        scroll.maxMagnification = ZoomController.range.upperBound
        scroll.contentView = CenteringClipView()
        scroll.contentView.drawsBackground = false
        let view = NSImageView()
        view.image = image
        view.imageScaling = .scaleAxesIndependently
        view.frame = NSRect(origin: .zero, size: Self.pixelSize(image))
        scroll.documentView = view
        let pan = NSPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        let double = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleClick(_:)))
        double.numberOfClicksRequired = 2
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(double)
        context.coordinator.scroll = scroll
        zoom.scroll = scroll
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.magnified),
                                               name: NSScrollView.didEndLiveMagnifyNotification, object: scroll)
        scroll.onLayout = { [weak scroll] first in
            guard let scroll else { return }
            let fit = Self.fitLevel(scroll)
            zoom.fitLevel = fit
            if first { scroll.magnification = fit; zoom.follow(fit); zoom.center() }
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSImageView, view.image !== image else { return }
        view.image = image
        view.frame = NSRect(origin: .zero, size: Self.pixelSize(image))
    }

    /// The image at its real size in points (Retina images keep their pixel density).
    static func pixelSize(_ image: NSImage) -> NSSize {
        guard let rep = image.representations.first, rep.pixelsWide > 0 else { return image.size }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        return NSSize(width: CGFloat(rep.pixelsWide) / scale, height: CGFloat(rep.pixelsHigh) / scale)
    }

    static func fitLevel(_ scroll: NSScrollView) -> CGFloat {
        guard let doc = scroll.documentView, doc.frame.width > 0, doc.frame.height > 0 else { return 1 }
        let box = scroll.frame.size
        let margin: CGFloat = 24
        return min(1, max(ZoomController.range.lowerBound,
                          min((box.width - margin) / doc.frame.width, (box.height - margin) / doc.frame.height)))
    }

    @MainActor
    final class Coordinator: NSObject {
        let zoom: ZoomController
        weak var scroll: NSScrollView?
        private var start: NSPoint = .zero
        init(zoom: ZoomController) { self.zoom = zoom }

        @objc func magnified() { if let scroll { zoom.follow(scroll.magnification) } }

        /// Drag to move around a zoomed image.
        @objc func pan(_ g: NSPanGestureRecognizer) {
            guard let scroll else { return }
            if g.state == .began { start = scroll.contentView.bounds.origin; NSCursor.closedHand.push() }
            let t = g.translation(in: scroll)
            let m = scroll.magnification
            scroll.contentView.scroll(to: NSPoint(x: start.x - t.x / m, y: start.y + t.y / m))
            scroll.reflectScrolledClipView(scroll.contentView)
            if g.state == .ended || g.state == .cancelled { NSCursor.pop() }
        }

        /// Double-click: fitted ↔ actual size, around the point clicked.
        @objc func doubleClick(_ g: NSClickGestureRecognizer) {
            guard let scroll, let view = scroll.documentView else { return }
            let point = g.location(in: view)
            if abs(scroll.magnification - zoom.fitLevel) < 0.01 { zoom.set(max(1, zoom.fitLevel * 2), at: point) }
            else { zoom.fit() }
        }
    }
}

/// Reports its first layout (to open fitted) and later resizes (the fit level changes with the window).
private final class CenteringScrollView: NSScrollView {
    var onLayout: ((Bool) -> Void)?
    private var laidOut = false
    override func layout() {
        super.layout()
        guard frame.width > 0 else { return }
        onLayout?(!laidOut)
        laidOut = true
    }
    /// ⌘-scroll zooms around the pointer, as in Preview; plain scrolling moves.
    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.command), let doc = documentView else { return super.scrollWheel(with: event) }
        let factor = 1 + event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.01 : 0.1)
        setMagnification(min(max(magnification * factor, minMagnification), maxMagnification),
                         centeredAt: doc.convert(event.locationInWindow, from: nil))
        NotificationCenter.default.post(name: NSScrollView.didEndLiveMagnifyNotification, object: self)
    }
}

/// Keeps an image smaller than the window in its center (an NSScrollView pins it to a corner otherwise).
private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposed)
        guard let doc = documentView else { return rect }
        if rect.width > doc.frame.width { rect.origin.x = (doc.frame.width - rect.width) / 2 }
        if rect.height > doc.frame.height { rect.origin.y = (doc.frame.height - rect.height) / 2 }
        return rect
    }
}

extension ZoomController {
    /// A visual's web view: pinch zooms natively, the controls change the page zoom.
    func attach(_ web: WKWebView) {
        self.web = web
        web.allowsMagnification = true
    }
}
