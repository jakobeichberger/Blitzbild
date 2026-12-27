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
    }
}
