import AppKit
import ScreenCaptureKit

/// Nimmt einen Bereich fortlaufend auf, während der Nutzer darin scrollt.
@MainActor
final class ScrollCapture {
    private let frame: CGRect
    private let screen: NSScreen
    private let onFinish: (Result<CGImage?, Error>) -> Void
    private var border: NSPanel?
    private var controls: NSPanel?
    private let label = NSTextField(labelWithString: "Jetzt langsam nach unten scrollen")
    private var isRunning = false
    private var isCancelled = false

    init(frame: CGRect, screen: NSScreen, onFinish: @escaping (Result<CGImage?, Error>) -> Void) {
        self.frame = frame
        self.screen = screen
        self.onFinish = onFinish
    }

    func start() {
        isRunning = true
        border = AreaBorder.show(around: frame, color: .controlAccentColor)
        showControls()
        Task {
            do {
                let image = try await run()
                close()
                onFinish(.success(isCancelled ? nil : image))
            } catch {
                close()
                onFinish(.failure(error))
            }
        }
    }

    func finish() { isRunning = false }

    func cancel() {
        isCancelled = true
        isRunning = false
    }

    private func run() async throws -> CGImage? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { throw ScreenCapture.NoDisplay() }
        let own = content.windows.filter { $0.owningApplication?.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingWindows: own)
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: frame.minX - screen.frame.minX, y: screen.frame.maxY - frame.maxY,
                                   width: frame.width, height: frame.height)
        config.width = Int(frame.width * screen.backingScaleFactor)
        config.height = Int(frame.height * screen.backingScaleFactor)
        config.showsCursor = false
        config.captureResolution = .best
        config.colorSpaceName = CGColorSpace.sRGB

        guard let stitcher = ScrollStitcher(first: try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config))
        else { throw TooSmall() }
        var idle = 0
        while isRunning {
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let step = await Task.detached(priority: .userInitiated) { stitcher.add(image) }.value
            switch step {
            case .added: label.stringValue = "\(stitcher.resultHeight.formatted()) Pixel hoch"
            case .lost: label.stringValue = "Zu schnell – ein Stück zurückscrollen"
            case .unchanged: break
            }
            idle = step == .unchanged ? idle + 1 : 0
            if stitcher.resultHeight >= ScrollStitcher.maxHeight { break }
            try await Task.sleep(for: .milliseconds(Self.pause(idle: idle)))
        }
        return stitcher.makeImage()
    }

    /// Steht die Seite, wird seltener aufgenommen. Höchstens 120 ms, sonst ginge beim Losscrollen der Anschluss verloren.
    nonisolated static func pause(idle: Int) -> Int { min(120, 30 + 10 * max(0, idle - 5)) }

    struct TooSmall: LocalizedError {
        var errorDescription: String? { "Der Bereich ist zu klein. Wähle mindestens 64 × 32 Pixel." }
    }

    private func showControls() {
        label.textColor = .white
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        label.frame = CGRect(x: 14, y: 12, width: 240, height: 16)
        let done = ToolbarButton(symbol: "checkmark", title: "Fertig") { [weak self] in self?.finish() }
        let stop = ToolbarButton(symbol: "xmark", title: "Abbrechen") { [weak self] in self?.cancel() }
        let bar = Toolbar(buttons: [done, stop], vertical: false)
        let size = CGSize(width: 260 + bar.frame.width, height: bar.frame.height)
        let view = NSView(frame: CGRect(origin: .zero, size: size))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor(white: 0.13, alpha: 0.96).cgColor
        view.layer?.cornerRadius = 9
        bar.layer?.borderWidth = 0
        bar.setFrameOrigin(CGPoint(x: 260, y: 0))
        view.addSubview(label)
        view.addSubview(bar)

        let area = screen.visibleFrame
        // Neben den Bereich, sonst an seinen unteren Rand. Mit aufgenommen wird die Leiste nie.
        var y = frame.minY - size.height - 10
        if y < area.minY { y = frame.maxY + 10 + size.height <= area.maxY ? frame.maxY + 10 : area.minY + 10 }
        let x = min(max(frame.midX - size.width / 2, area.minX + 8), area.maxX - size.width - 8)
        let panel = NSPanel(contentRect: CGRect(origin: CGPoint(x: x, y: y), size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = view
        panel.orderFrontRegardless()
        controls = panel
    }

    private func close() {
        border?.orderOut(nil)
        controls?.orderOut(nil)
        border = nil
        controls = nil
    }
}

/// Rahmen um den Bereich, der gerade aufgenommen wird.
@MainActor
enum AreaBorder {
    static func show(around frame: CGRect, color: NSColor) -> NSPanel {
        let panel = NSPanel(contentRect: frame.insetBy(dx: -3, dy: -3), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = NSView()
        view.wantsLayer = true
        view.layer?.borderWidth = 2
        view.layer?.borderColor = color.cgColor
        panel.contentView = view
        panel.orderFrontRegardless()
        return panel
    }
}
