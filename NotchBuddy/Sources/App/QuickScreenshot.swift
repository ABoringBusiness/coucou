#if !APPSTORE
import AppKit
import QuartzCore

@MainActor
final class QuickScreenshot {
    static let shared = QuickScreenshot()

    private var running = false
    private var thumbnail: ScreenshotThumbnail? = nil
    private static var folder: URL { CaptureHistory.folder }

    private init() {}

    func take() {
        guard !running else { return }
        guard CGPreflightScreenCaptureAccess() else {
            appendAppLog("nb.log", "[Screenshot] no Screen Recording permission: asking")
            _ = CGRequestScreenCaptureAccess()
            AppState.shared.noteMessage = String(localized: "capture.permission")
            NotificationCenter.default.post(name: .hookExpand, object: IslandView.note)
            return
        }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main,
              let primary = NSScreen.screens.first else { return }
        let f = screen.frame
        let rect = [f.minX, primary.frame.maxY - f.maxY, f.width, f.height]
            .map { String(Int($0.rounded())) }
            .joined(separator: ",")
        let corner = screen.visibleFrame
        thumbnail?.close(animated: false)
        thumbnail = nil
        let wasOpen = AppState.shared.mode == .expanded
        if wasOpen {
            NotificationCenter.default.post(name: .islandCollapse, object: nil)
        }
        let file = CaptureHistory.file("Screenshot")
        running = true
        Task { @MainActor in
            if wasOpen { try? await Task.sleep(for: .milliseconds(320)) }
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            task.arguments = ["-R", rect, file.path]
            task.terminationHandler = { _ in
                Task { @MainActor in QuickScreenshot.shared.finished(file, corner: corner) }
            }
            do {
                try task.run()
                appendAppLog("nb.log", "[Screenshot] capturing \(rect)")
            } catch {
                self.running = false
                appendAppLog("nb.log", "[Screenshot] screencapture failed: \(error)")
            }
        }
    }

    private func finished(_ file: URL, corner: NSRect) {
        running = false
        guard let png = try? Data(contentsOf: file), let image = NSImage(data: png) else { return }
        CapturePaste.put(png: png, image: image, transient: false)
        let shot = ScreenshotThumbnail(url: file, png: png, image: image, corner: corner)
        shot.onClose = { [weak self, weak shot] in
            if let self, self.thumbnail === shot { self.thumbnail = nil }
        }
        thumbnail = shot
        shot.show()
        CaptureHistory.shared.added(keeping: Set([file, ScreenCapture.shared.url].compactMap { $0 }))
    }
}

@MainActor
final class ScreenshotThumbnail {
    let url: URL
    let png: Data
    var onClose: (() -> Void)?
    private let panel: NSPanel
    private let home: NSRect
    private var timer = 0
    private var dragging = false
    private static let staySeconds: Double = 5.0
    private static let stayAfterHover: Double = 2.0

    init(url: URL, png: Data, image: NSImage, corner: NSRect) {
        self.url = url
        self.png = png
        let ratio = max(0.5, min(2.2, image.size.width / max(1, image.size.height)))
        let h: CGFloat = 104
        let w = round(h * ratio)
        let homeRect = NSRect(x: corner.maxX - w - 18, y: corner.minY + 18, width: w, height: h)
        self.home = homeRect
        let p = FlowPillPanel(
            contentRect: homeRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.becomesKeyOnlyIfNeeded = true
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = ScreenshotThumbnailView(frame: NSRect(origin: .zero, size: homeRect.size), image: image)
        p.contentView = view
        self.panel = p
        view.owner = self
    }

    func show() {
        panel.alphaValue = 0
        panel.setFrameOrigin(NSPoint(x: home.minX + 24, y: home.minY))
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(home, display: true)
            panel.animator().alphaValue = 1
        }
        schedule(after: Self.staySeconds)
    }

    private func schedule(after seconds: Double) {
        timer += 1
        let gen = timer
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, self.timer == gen, !self.dragging else { return }
            self.close(animated: true)
        }
    }

    func close(animated: Bool) {
        timer += 1
        if !animated {
            panel.orderOut(nil)
            onClose?()
            return
        }
        let target = NSRect(x: home.minX + home.width + 32, y: home.minY, width: home.width, height: home.height)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                self?.panel.orderOut(nil)
                self?.onClose?()
            }
        })
    }

    func hover(_ inside: Bool) {
        if inside { timer += 1 } else { schedule(after: Self.stayAfterHover) }
    }

    func open() {
        NSWorkspace.shared.open(url)
        close(animated: false)
    }

    func swipe(_ dx: CGFloat) {
        let d = max(0, dx)
        panel.setFrameOrigin(NSPoint(x: home.minX + d, y: home.minY))
        panel.alphaValue = max(0.2, 1 - d / 220)
    }

    func swipeEnded(_ dx: CGFloat) {
        if dx > 50 {
            close(animated: true)
            return
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(home, display: true)
            panel.animator().alphaValue = 1
        }
    }

    func dragBegan() {
        dragging = true
        timer += 1
        panel.alphaValue = 0
    }

    func dragEnded(dropped: Bool) {
        dragging = false
        if dropped {
            close(animated: false)
        } else {
            panel.alphaValue = 1
            schedule(after: Self.stayAfterHover)
        }
    }
}

final class ScreenshotThumbnailView: NSView, NSDraggingSource {
    weak var owner: ScreenshotThumbnail?
    private let image: NSImage
    private var downAt: NSPoint? = nil
    private enum Gesture { case none, swipe, drag }
    private var gesture = Gesture.none

    init(frame: NSRect, image: NSImage) {
        self.image = image
        super.init(frame: frame)
        wantsLayer = true
        layer?.contents = image
        layer?.contentsGravity = .resizeAspectFill
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.38).cgColor
        layer?.backgroundColor = NSColor.black.cgColor
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { owner?.hover(true) }
    override func mouseExited(with event: NSEvent) { owner?.hover(false) }

    override func mouseDown(with event: NSEvent) {
        downAt = NSEvent.mouseLocation
        gesture = .none
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = downAt else { return }
        let p = NSEvent.mouseLocation
        let dx = p.x - start.x, dy = p.y - start.y
        switch gesture {
        case .none:
            guard hypot(dx, dy) > 4 else { return }
            if dx > 0 && abs(dx) > abs(dy) * 1.5 {
                gesture = .swipe
                owner?.swipe(dx)
            } else {
                gesture = .drag
                startDrag(event)
            }
        case .swipe:
            owner?.swipe(dx)
        case .drag:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { downAt = nil; gesture = .none }
        guard let start = downAt else { return }
        switch gesture {
        case .none:  owner?.open()
        case .swipe: owner?.swipeEnded(NSEvent.mouseLocation.x - start.x)
        case .drag:  break
        }
    }

    private func startDrag(_ event: NSEvent) {
        guard let owner else { return }
        let item = NSPasteboardItem()
        item.setString(owner.url.absoluteString, forType: .fileURL)
        item.setData(owner.png, forType: .png)
        let drag = NSDraggingItem(pasteboardWriter: item)
        drag.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [drag], event: event, source: self)
        owner.dragBegan()
    }

    nonisolated func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    nonisolated func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let dropped = operation != []
        MainActor.assumeIsolated { owner?.dragEnded(dropped: dropped) }
    }
}
#endif
