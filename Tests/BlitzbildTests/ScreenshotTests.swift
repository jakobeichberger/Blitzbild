import AppKit
import XCTest
@testable import Blitzbild

/// Erzeugt die Bilder für README und App Store aus einem erfundenen Schreibtisch:
/// SCREENSHOT_DIR=docs/images swift test --filter ScreenshotTests
@MainActor
final class ScreenshotTests: XCTestCase {
    private let size = CGSize(width: 1440, height: 900)
    private var window: NSWindow!
    private var view: OverlayView!

    private func text(_ string: String, _ x: CGFloat, _ y: CGFloat, _ points: CGFloat, _ weight: NSFont.Weight = .regular, _ color: NSColor = .black) {
        (string as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: points, weight: weight), .foregroundColor: color])
    }

    private func desktop() -> CGImage {
        let context = CGContext(data: nil, width: 2880, height: 1800, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: 1800)
        context.scaleBy(x: 2, y: -2)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        NSGradient(starting: NSColor(srgbRed: 0.35, green: 0.65, blue: 0.95, alpha: 1), ending: NSColor(srgbRed: 0.45, green: 0.3, blue: 0.75, alpha: 1))!
            .draw(in: CGRect(origin: .zero, size: size), angle: 60)
        NSColor.white.setFill()
        NSBezierPath(roundedRect: CGRect(x: 220, y: 110, width: 1000, height: 660), xRadius: 14, yRadius: 14).fill()
        for (index, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: CGRect(x: 240 + index * 22, y: 128, width: 13, height: 13)).fill()
        }
        text("Besucherzahlen im Freibad", 290, 185, 34, .bold)
        text("Auswertung für die Sommersaison", 290, 230, 18, .regular, .darkGray)
        let values: [CGFloat] = [90, 140, 210, 260, 235, 120]
        let curve = NSBezierPath()
        curve.lineWidth = 4
        for (index, value) in values.enumerated() {
            let point = CGPoint(x: 326 + CGFloat(index) * 85, y: 570 - value)
            index == 0 ? curve.move(to: point) : curve.line(to: point)
            text(["Apr", "Mai", "Jun", "Jul", "Aug", "Sep"][index], point.x - 17, 580, 17, .medium, .darkGray)
        }
        NSColor(srgbRed: 0.15, green: 0.5, blue: 0.9, alpha: 1).setStroke()
        curve.stroke()
        text("Stärkster Monat: Juli", 850, 310, 20, .semibold)
        text("Mehr als doppelt so viele", 850, 345, 17)
        text("Gäste wie im April", 850, 370, 17)
        text("Kennwort: sommer-1234", 850, 430, 17)
        text("Mehr unter www.example.com", 850, 490, 17)
        return context.makeImage()!
    }

    private func mouse(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: CGPoint(x: p.x, y: size.height - p.y), modifierFlags: [], timestamp: 0,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func drag(_ a: CGPoint, _ b: CGPoint) {
        view.mouseDown(with: mouse(.leftMouseDown, a))
        view.mouseDragged(with: mouse(.leftMouseDragged, b))
        view.mouseUp(with: mouse(.leftMouseUp, b))
    }

    private func press(_ tool: Tool) throws {
        try XCTUnwrap(view.subviews.flatMap(\.subviews).compactMap { $0 as? ToolbarButton }.first { $0.toolTip == tool.title }).performClick(nil)
    }

    private func write(_ name: String, to folder: String) throws {
        // Den Hintergrund zeichnet sonst eine eigene Ebene hinter der Auswahl. Ohne Alphakanal, wie es der App Store verlangt.
        let overlay = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2880, pixelsHigh: 1800, bitsPerSample: 8, samplesPerPixel: 4,
                                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        overlay.size = size
        view.cacheDisplay(in: view.bounds, to: overlay)
        let context = try XCTUnwrap(CGContext(data: nil, width: 2880, height: 1800, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let area = CGRect(x: 0, y: 0, width: 2880, height: 1800)
        context.draw(view.image, in: area)
        context.draw(try XCTUnwrap(overlay.cgImage), in: area)
        let result = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
        try result.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
    }

    func testScreenshots() async throws {
        guard let folder = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { throw XCTSkip("Nur mit SCREENSHOT_DIR") }
        for key in [OverlayView.colorKey, OverlayView.widthKey] { UserDefaults.standard.removeObject(forKey: key) }
        window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        view = OverlayView(frame: CGRect(origin: .zero, size: size), image: desktop())
        window.contentView = view

        drag(CGPoint(x: 265, y: 165), CGPoint(x: 1160, y: 620))
        _ = try await XCTUnwrap(view.recognizedText).value
        while view.textLines.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        try write("texterkennung.png", to: folder)

        try press(.rectangle)
        drag(CGPoint(x: 545, y: 295), CGPoint(x: 617, y: 612))
        try press(.arrow)
        drag(CGPoint(x: 835, y: 324), CGPoint(x: 632, y: 330))
        try press(.pixelate)
        drag(CGPoint(x: 927, y: 428), CGPoint(x: 1050, y: 454))
        try press(.step)
        drag(CGPoint(x: 825, y: 440), CGPoint(x: 825, y: 440))
        try write("markieren.png", to: folder)
    }
}
