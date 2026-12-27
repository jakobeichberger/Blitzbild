import AppKit
import Carbon.HIToolbox
import XCTest
@testable import Blitzbild

@MainActor
final class FeatureTests: XCTestCase {
    private func textShot(_ text: String) -> Shot {
        let context = CGContext(data: nil, width: 1200, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSColor.white.setFill()
        CGRect(x: 0, y: 0, width: 1200, height: 200).fill()
        (text as NSString).draw(at: CGPoint(x: 40, y: 70), withAttributes: [.font: NSFont.systemFont(ofSize: 48)])
        return Shot(image: context.makeImage()!, scale: 2, frame: CGRect(x: 10, y: 20, width: 600, height: 100))
    }

    func testRecognizesGermanText() async throws {
        let text = try await TextRecognition.recognize(in: textShot("Grüße aus der Straße 42").image)
        XCTAssertEqual(text, "Grüße aus der Straße 42")
    }

    func testHistoryKeepsNewestTenAndRestoresPixels() throws {
        let history = History()
        for number in 1...12 { history.add(textShot("Nummer \(number)")) }
        XCTAssertEqual(history.entries.count, 10)
        let shot = try XCTUnwrap(history.entries.first?.shot)
        XCTAssertEqual([shot.image.width, shot.image.height], [1200, 200])
        XCTAssertEqual(shot.size, CGSize(width: 600, height: 100))
        history.clear()
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testWindowsAreMappedToTheirScreen() {
        let windows = [CGRect(x: 2600, y: 0, width: 300, height: 200), CGRect(x: 0, y: 0, width: 500, height: 500),
                       CGRect(x: 2400, y: -100, width: 400, height: 300)]
        XCTAssertEqual(ScreenCapture.localize(windows, to: CGRect(x: 2560, y: -190, width: 2560, height: 1440)),
                       [CGRect(x: 40, y: 190, width: 300, height: 200), CGRect(x: 0, y: 90, width: 240, height: 300)])
    }

    func testVideoCodecByResolution() {
        XCTAssertEqual(VideoRecorder.codec(width: 3840, height: 2160), .h264)
        XCTAssertEqual(VideoRecorder.codec(width: 5120, height: 2880), .hevc)
    }

    private func shortcut(_ code: Int, _ characters: String, _ flags: NSEvent.ModifierFlags) -> Shortcut? {
        Shortcut(event: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                         context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                         isARepeat: false, keyCode: UInt16(code))!)
    }

    func testCustomShortcut() throws {
        XCTAssertNil(shortcut(kVK_ANSI_A, "a", []))
        XCTAssertNil(shortcut(kVK_ANSI_A, "A", .shift))
        XCTAssertEqual(shortcut(kVK_F5, "", [])?.title, "F5")
        let new = try XCTUnwrap(shortcut(kVK_ANSI_K, "k", [.command, .option]))
        XCTAssertEqual(new.modifiers, cmdKey | optionKey)
        XCTAssertTrue(new.title.hasPrefix("⌥⌘"))
        XCTAssertEqual(Shortcut(dictionary: new.dictionary), new)
    }
}
