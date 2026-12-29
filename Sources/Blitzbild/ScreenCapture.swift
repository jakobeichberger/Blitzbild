import AppKit
import ScreenCaptureKit

struct CapturedScreen {
    let screen: NSScreen
    let image: CGImage
    /// Sichtbare Fenster von vorn nach hinten, Ursprung oben links auf diesem Bildschirm.
    var windows: [CGRect] = []

    /// Schneidet einen Bereich in Cocoa-Koordinaten aus, begrenzt auf diesen Bildschirm.
    func crop(_ frame: CGRect) -> Shot? { Self.crop(image, screenFrame: screen.frame, to: frame) }

    static func crop(_ image: CGImage, screenFrame: CGRect, to frame: CGRect) -> Shot? {
        let visible = frame.intersection(screenFrame), scale = CGFloat(image.width) / screenFrame.width
        guard !visible.isEmpty else { return nil }
        let pixels = CGRect(x: (visible.minX - screenFrame.minX) * scale, y: (screenFrame.maxY - visible.maxY) * scale,
                            width: visible.width * scale, height: visible.height * scale).integral
        return image.cropping(to: pixels).map { Shot(image: $0, scale: scale, frame: visible) }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    static var underMouse: NSScreen? { screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? main }
}

enum ScreenCapture {
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!

    struct NoDisplay: LocalizedError {
        var errorDescription: String? { "Es ist gerade kein aktiver Bildschirm verfügbar." }
    }

    /// Nimmt die angegebenen Bildschirme in voller Pixelauflösung auf.
    @MainActor
    static func capture(_ screens: [NSScreen]) async throws -> [CapturedScreen] {
        let windows = visibleWindows()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        var result: [CapturedScreen] = []
        for screen in screens {
            guard let id = screen.displayID,
                  let display = content.displays.first(where: { $0.displayID == id }) else { continue }
            let config = SCStreamConfiguration()
            config.width = Int(screen.frame.width * screen.backingScaleFactor)
            config.height = Int(screen.frame.height * screen.backingScaleFactor)
            config.showsCursor = false
            config.captureResolution = .best
            config.colorSpaceName = CGColorSpace.sRGB
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            result.append(CapturedScreen(screen: screen, image: image, windows: localize(windows, to: CGDisplayBounds(id))))
        }
        if result.isEmpty { throw NoDisplay() }
        return result
    }

    /// Rechnet globale Fensterrahmen auf einen Bildschirm um und lässt Unsichtbares weg.
    static func localize(_ windows: [CGRect], to display: CGRect) -> [CGRect] {
        windows.map { $0.intersection(display) }
            .filter { !$0.isNull && $0.width >= 40 && $0.height >= 40 }
            .map { $0.offsetBy(dx: -display.minX, dy: -display.minY).integral }
    }

    private static func visibleWindows() -> [CGRect] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
    }
}
