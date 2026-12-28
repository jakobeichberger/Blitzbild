import AppKit
import XCTest
@testable import Blitzbild

/// Bedient die Auswahl mit künstlichen Ereignissen, ohne ein Fenster zu zeigen.
@MainActor
final class OverlayTests: XCTestCase {
    private var window: NSWindow!
    private var view: OverlayView!
    private var actions: [OverlayAction] = []
    private let size = CGSize(width: 1000, height: 700)

    override func setUp() async throws {
        let context = CGContext(data: nil, width: 2000, height: 1400, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSColor.white.setFill()
        CGRect(x: 0, y: 0, width: 2000, height: 1400).fill()
        for y in stride(from: 20, to: 1400, by: 80) {
            ("Geheimer Testtext in Zeile \(y), der verpixelt werden kann – äöüß" as NSString)
                .draw(at: CGPoint(x: 40, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: 44)])
        }
        UserDefaults.standard.removeObject(forKey: OverlayView.colorKey)
        UserDefaults.standard.removeObject(forKey: OverlayView.widthKey)
        window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        view = OverlayView(frame: CGRect(origin: .zero, size: size), image: context.makeImage()!,
                           windows: [CGRect(x: 500, y: 300, width: 200, height: 150), CGRect(x: 450, y: 250, width: 400, height: 300)])
        actions = []
        view.onAction = { [unowned self] in actions.append($0) }
        window.contentView = view
        window.makeFirstResponder(view)
    }

    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: size.height - y), modifierFlags: flags, timestamp: 0,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func drag(_ points: (CGFloat, CGFloat)..., flags: NSEvent.ModifierFlags = []) {
        view.mouseDown(with: mouse(.leftMouseDown, points[0].0, points[0].1, flags))
        points.dropFirst().forEach { view.mouseDragged(with: mouse(.leftMouseDragged, $0.0, $0.1, flags)) }
        view.mouseUp(with: mouse(.leftMouseUp, points.last!.0, points.last!.1, flags))
    }

    private func command(_ character: String) {
        _ = view.performKeyEquivalent(with: key(event: character, .command))
    }

    private func key(event characters: String, _ flags: NSEvent.ModifierFlags, code: UInt16 = 0) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                         context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    private func press(_ title: String) throws {
        let bars = view.subviews.filter { !$0.isHidden }
        let button = try XCTUnwrap(bars.flatMap(\.subviews).compactMap { $0 as? ToolbarButton }.first { $0.toolTip == title }, title)
        button.performClick(nil)
    }

    private func write(_ rep: NSBitmapImageRep, _ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] else { return }
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
    }

    private func snapshot(_ name: String) throws {
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        try write(rep, name)
    }

    func testSelectMoveAndResize() {
        drag((100, 100), (300, 250))
        XCTAssertEqual(view.selection, CGRect(x: 100, y: 100, width: 200, height: 150))
        drag((200, 180), (250, 200))
        XCTAssertEqual(view.selection, CGRect(x: 150, y: 120, width: 200, height: 150))
        drag((350, 270), (400, 300))
        XCTAssertEqual(view.selection, CGRect(x: 150, y: 120, width: 250, height: 180))
        drag((275, 200), (5000, 5000))
        XCTAssertEqual(view.selection, CGRect(x: 750, y: 520, width: 250, height: 180))
        view.keyDown(with: key(event: "", [], code: 123))
        XCTAssertEqual(view.selection?.minX, 749)
    }

    func testClickWithoutDragSelectsNothing() {
        drag((100, 100), (101, 101))
        XCTAssertNil(view.selection)
        command("c")
        XCTAssertEqual(actions, [])
    }

    func testShortcuts() {
        command("a")
        XCTAssertEqual(view.selection, view.bounds)
        command("c")
        command("s")
        view.keyDown(with: key(event: "\u{1b}", [], code: 53))
        XCTAssertEqual(actions, [.copy, .save, .cancel])
    }

    func testOptionDragCopiesImmediately() {
        drag((100, 100), (300, 250), flags: .option)
        XCTAssertEqual(actions, [.copy])
    }

    func testToolbarsStayOnScreen() {
        for (a, b) in [((0, 0), (1000, 700)), ((900, 600), (1000, 700)), ((0, 0), (30, 30)), ((0, 650), (60, 700)), ((400, 0), (1000, 20))]
            as [((CGFloat, CGFloat), (CGFloat, CGFloat))] {
            view.clearSelection()
            drag(a, b)
            let bars = view.subviews.filter { !$0.isHidden }
            XCTAssertEqual(bars.count, 2)
            bars.forEach { XCTAssertTrue(view.bounds.contains($0.frame), "\(a) \(b): \($0.frame)") }
            XCTAssertFalse(bars[0].frame.intersects(bars[1].frame), "\(a) \(b)")
        }
    }

    func testAnnotateUndoAndRender() throws {
        drag((60, 100), (800, 500))
        let plain = try XCTUnwrap(view.render()?.dataProvider?.data as Data?)
        try press("Rechteck"); drag((90, 130), (300, 200))
        try press("Pfeil"); drag((600, 420), (330, 210))
        try press("Verpixeln"); drag((80, 260), (450, 330))
        try press("Textmarker"); drag((90, 360), (400, 360))
        try press("Stift"); drag((500, 130), (540, 180), (580, 130), (620, 180), (660, 130))
        try press("Nummerierte Schritte"); drag((700, 200), (700, 200)); drag((700, 250), (700, 250))
        try press("Farbe"); try press("Blau")
        try press("Text"); drag((480, 440), (480, 440))
        let editor = try XCTUnwrap(view.subviews.compactMap { $0 as? NSTextView }.first)
        editor.insertText("Größe prüfen", replacementRange: NSRange(location: NSNotFound, length: 0))
        try press("Farbe")
        try snapshot("overlay.png")

        let result = try XCTUnwrap(view.render())
        XCTAssertEqual([result.width, result.height], [1480, 800])
        XCTAssertTrue(view.subviews.allSatisfy { !($0 is NSTextView) })
        try write(NSBitmapImageRep(cgImage: result), "result.png")
        XCTAssertNotEqual(result.dataProvider?.data as Data?, plain)
        for _ in 0..<8 { command("z") }
        XCTAssertEqual(view.render()?.dataProvider?.data as Data?, plain)
    }

    func testClickSelectsFrontmostWindow() throws {
        view.trackCursor(CGPoint(x: 600, y: 350))
        try snapshot("hover.png")
        drag((600, 350), (600, 350))
        XCTAssertEqual(view.selection, CGRect(x: 500, y: 300, width: 200, height: 150))
        view.clearSelection()
        drag((460, 260), (460, 260))
        XCTAssertEqual(view.selection, CGRect(x: 450, y: 250, width: 400, height: 300))
    }

    func testInstantActionRunsAfterSelection() {
        view.instantAction = .text
        drag((100, 100), (300, 250))
        XCTAssertEqual(actions, [.text])
        XCTAssertTrue(view.subviews.allSatisfy(\.isHidden))
    }

    func testEscapeFirstPutsToolAway() throws {
        drag((100, 100), (300, 250))
        try press("Stift")
        let escape = key(event: "\u{1b}", [], code: 53)
        view.keyDown(with: escape)
        XCTAssertEqual(actions, [])
        view.keyDown(with: escape)
        XCTAssertEqual(actions, [.cancel])
    }

    func testTextIsRecognizedInBackgroundWithoutPixelatedParts() async throws {
        drag((0, 0), (1000, 200))
        let plain = try XCTUnwrap(view.recognizedText)
        let text = try await plain.value.text
        XCTAssertTrue(text.contains("Geheimer Testtext"), text)

        try press("Verpixeln")
        drag((12, 10), (1000, 200)) // Neben dem Eckgriff beginnen.
        let hidden = try await XCTUnwrap(view.recognizedText).value.text
        XCTAssertFalse(hidden.contains("Geheimer"), hidden)
        command("z")
        let restored = try await XCTUnwrap(view.recognizedText).value.text
        XCTAssertEqual(restored, text)
        view.clearSelection()
        XCTAssertNil(view.recognizedText)
    }

    func testRecognizedLinesAreHighlightedAndCopiedByClick() async throws {
        UserDefaults.standard.removeObject(forKey: OverlayView.highlightKey)
        defer { UserDefaults.standard.removeObject(forKey: OverlayView.highlightKey) }
        func pixels() -> Data? {
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            return rep.tiffRepresentation
        }
        drag((10, 100), (990, 400))
        let export = view.render()?.dataProvider?.data as Data?
        let bare = pixels()
        _ = try await XCTUnwrap(view.recognizedText).value
        for _ in 0..<50 where view.textLines.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let line = try XCTUnwrap(view.textLines.first { $0.text.contains("Geheimer Testtext") })
        XCTAssertTrue(view.selection!.contains(line.rect))
        XCTAssertNotEqual(pixels(), bare)
        XCTAssertEqual(view.render()?.dataProvider?.data as Data?, export)
        view.trackCursor(CGPoint(x: line.rect.midX, y: line.rect.midY))
        try snapshot("highlight.png")

        // Mit Werkzeug oder abgeschaltet: keine Markierung und kein Kopieren.
        view.trackCursor(nil)
        try press("Stift")
        try press("Stift")
        UserDefaults.standard.set(false, forKey: OverlayView.highlightKey)
        XCTAssertEqual(pixels(), bare)
        let point = (line.rect.midX, line.rect.midY)
        drag(point, point)
        XCTAssertEqual(actions, [])
        UserDefaults.standard.removeObject(forKey: OverlayView.highlightKey)
        drag(point, point)
        XCTAssertEqual(actions, [.line(line.text)])

        // Ziehen verschiebt weiterhin die Auswahl und verwirft die alten Zeilen.
        drag(point, (point.0, point.1 + 50))
        XCTAssertEqual(actions.count, 1)
        XCTAssertEqual(view.selection?.minY, 150)
        XCTAssertTrue(view.textLines.isEmpty)
    }

    func testColorIsRemembered() throws {
        drag((100, 100), (600, 500))
        try press("Farbe"); try press("Grün")
        XCTAssertEqual(UserDefaults.standard.string(forKey: OverlayView.colorKey), "Grün")
    }

    func testNewActionsHaveShortcuts() {
        drag((100, 100), (300, 250))
        "ptegr".forEach { command(String($0)) }
        XCTAssertEqual(actions, [.pin, .text, .claude, .search, .record])
    }
}
