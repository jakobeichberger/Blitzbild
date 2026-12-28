import AVFoundation
import AppKit
import XCTest
@testable import Blitzbild

/// Nimmt wirklich auf: BLITZBILD_LIVE=1 swift test --filter LiveTests
@MainActor
final class LiveTests: XCTestCase {
    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BLITZBILD_LIVE"] == "1", "nur auf Wunsch")
        try XCTSkipUnless(CGPreflightScreenCaptureAccess(), "keine Freigabe für Bildschirmaufnahme")
        try XCTSkipIf(CGDisplayIsAsleep(CGMainDisplayID()) != 0, "Bildschirm schläft")
    }

    func testCapturesEveryScreenInFullResolution() async throws {
        let captures = try await ScreenCapture.capture(NSScreen.screens)
        XCTAssertEqual(captures.count, NSScreen.screens.count)
        for capture in captures {
            XCTAssertEqual(CGFloat(capture.image.width), capture.screen.frame.width * capture.screen.backingScaleFactor)
        }
    }

    /// Scrollt ein eigenes Fenster und vergleicht die Länge des Ergebnisses mit dem Inhalt.
    func testScrollCaptureCollectsWholeDocument() async throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let area = CGRect(x: screen.frame.midX - 200, y: screen.frame.midY - 150, width: 400, height: 300)
        // Eigene Fenster lässt die Aufnahme weg, deshalb zeigt ein zweiter Prozess den Text.
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("blitzbild-scroll.swift")
        try """
        import AppKit
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window = NSPanel(contentRect: NSRect(x: \(area.minX), y: \(area.minY), width: 400, height: 300), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .floating
        let scroll = NSTextView.scrollableTextView()
        let text = scroll.documentView as! NSTextView
        text.string = (1...80).map { "Zeile \\($0): " + String($0 * 7919, radix: 7) + " und " + String($0 * 104729, radix: 26) }.joined(separator: "\\n")
        window.contentView = scroll
        window.orderFrontRegardless()
        text.layoutManager?.ensureLayout(for: text.textContainer!)
        text.sizeToFit()
        print("BEREIT \\(Int(text.frame.height))")
        fflush(stdout)
        var y = 0.0
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            Timer.scheduledTimer(withTimeInterval: 1 / 60.0, repeats: true) { _ in
                y = min(y + 6, text.frame.height - 300)
                scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { exit(0) }
        app.run()
        """.write(to: script, atomically: true, encoding: .utf8)
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["swift", script.path]
        process.standardOutput = pipe
        try process.run()
        defer { process.terminate() }
        let ready = await Task.detached { String(data: pipe.fileHandleForReading.availableData, encoding: .utf8) ?? "" }.value
        let documentHeight = try XCTUnwrap(Int(ready.split(separator: " ").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""), ready)
        try await Task.sleep(for: .milliseconds(500))

        let done = expectation(description: "fertig")
        var result: Result<CGImage?, Error>?
        let capture = ScrollCapture(frame: area, screen: screen) { result = $0; done.fulfill() }
        capture.start()
        try await Task.sleep(for: .seconds(7))
        capture.finish()
        await fulfillment(of: [done], timeout: 5)
        let image = try XCTUnwrap(try XCTUnwrap(result).get())
        if let folder = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] {
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder).appendingPathComponent("scroll.png"))
        }
        XCTAssertEqual(CGFloat(image.height), CGFloat(documentHeight) * screen.backingScaleFactor, accuracy: 4)
        let text = try await TextRecognition.start(image).value.text
        let missing = (1...80).filter { !text.contains("Zeile \($0):") }
        XCTAssertLessThanOrEqual(missing.count, 2, "\(missing)")
    }

    func testRecordsPlayableVideo() async throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let url = try Output.newFile("Video", "mp4", in: FileManager.default.temporaryDirectory)
        defer { try? FileManager.default.removeItem(at: url) }
        let done = expectation(description: "Datei fertig")
        var result: Result<URL, Error>?
        let recorder = VideoRecorder(url: url) { result = $0; done.fulfill() }
        try await recorder.start(frame: CGRect(x: screen.frame.minX + 100, y: screen.frame.minY + 100, width: 301, height: 200),
                                 screen: screen, systemAudio: false, microphone: false)
        try await Task.sleep(for: .seconds(2))
        recorder.stop()
        await fulfillment(of: [done], timeout: 10)
        _ = try XCTUnwrap(result).get()
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(size.height, 200 * screen.backingScaleFactor)
        XCTAssertEqual(size.width.truncatingRemainder(dividingBy: 2), 0)
        XCTAssertGreaterThan(duration, 1)

        let folder = FileManager.default.temporaryDirectory
        let range = CMTimeRange(start: CMTime(seconds: 0.3, preferredTimescale: 600), duration: CMTime(seconds: 0.7, preferredTimescale: 600))
        let short = try await VideoEditor.trim(url, to: range, output: Output.newFile("Kurz", "mp4", in: folder))
        let gif = try await VideoEditor.gif(url, range: range, output: Output.newFile("Video", "gif", in: folder))
        defer { [short, gif].forEach { try? FileManager.default.removeItem(at: $0) } }
        let shortDuration = try await AVURLAsset(url: short).load(.duration).seconds
        XCTAssertEqual(shortDuration, 0.7, accuracy: 0.05)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(gif as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 8)
    }
}
