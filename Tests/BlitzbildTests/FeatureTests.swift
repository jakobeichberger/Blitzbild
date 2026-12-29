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
        let text = try await TextRecognition.start(textShot("Grüße aus der Straße 42").image).value.text
        XCTAssertEqual(text, "Grüße aus der Straße 42")
    }

    /// Kleine Schrift auf einem ganzen 5K-Bildschirm, mit Zeilen über mehrere Kacheln und einer großen Überschrift.
    func testRecognizesSmallTextOnLargeScreen() async throws {
        let context = CGContext(data: nil, width: 5120, height: 2880, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSColor.white.setFill()
        CGRect(x: 0, y: 0, width: 5120, height: 2880).fill()
        let sentence = "Der schnelle braune Fuchs springt über den faulen Hund und läuft danach durch den Wald nach Hause"
        let long = Array(repeating: sentence, count: 3).joined(separator: " und ")
        ("Große Überschrift" as NSString).draw(at: CGPoint(x: 700, y: 2600), withAttributes: [.font: NSFont.systemFont(ofSize: 180)])
        for row in 0..<50 {
            (long as NSString).draw(at: CGPoint(x: 60, y: 50 + row * 48), withAttributes: [.font: NSFont.systemFont(ofSize: 24)])
        }
        let start = Date()
        let lines = try await TextRecognition.start(context.makeImage()!).value.text.split(separator: "\n").map(String.init)
        print("5K:", Date().timeIntervalSince(start), "s,", lines.count, "Zeilen")
        XCTAssertEqual(lines.first, "Große Überschrift")
        // Je nach macOS-Version trennt Vision vereinzelt eine Zeile; den Inhalt prüft der Vergleich darunter.
        XCTAssertTrue((49...53).contains(lines.count), "\(lines.count) Zeilen")
        let exact = lines.filter { $0 == long }.count
        XCTAssertGreaterThanOrEqual(exact, 47, lines.first { $0 != long && $0 != lines[0] } ?? "")
    }

    func testCancelledRecognitionStops() async {
        let task = TextRecognition.start(textShot("Abbruch").image)
        task.cancel()
        let result = await task.result
        if case .success = result { XCTFail("Abgebrochene Erkennung lieferte ein Ergebnis") }
    }

    func testHistoryKeepsNewestTenAndRestoresPixels() throws {
        let history = History()
        for number in 1...12 { history.add(textShot("Nummer \(number)")) }
        XCTAssertEqual(history.entries.count, 10)
        let shot = try XCTUnwrap(history.entries.first.flatMap { history.shot($0.id) })
        XCTAssertEqual([shot.image.width, shot.image.height], [1200, 200])
        XCTAssertEqual(shot.size, CGSize(width: 600, height: 100))
        history.clear()
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testStoredHistorySurvivesRestartAndIsSearchable() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        func files() -> Int { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".png") }.count }
        var history = History(folder: folder)
        history.add(textShot("Uralt"), date: Date(timeIntervalSinceNow: -31 * 24 * 3600))
        XCTAssertTrue(history.entries.isEmpty)
        for number in 1...12 { history.setText("Rechnung Müller \(number)", for: try XCTUnwrap(history.add(textShot("Nummer \(number)")))) }

        history = History(folder: folder)
        XCTAssertEqual([history.entries.count, files()], [12, 12])
        XCTAssertEqual(history.search("muller RECHNUNG").count, 12)
        XCTAssertEqual(history.search("müller 11").map(\.text), ["Rechnung Müller 11"])
        XCTAssertTrue(history.search("Angebot").isEmpty)
        XCTAssertEqual(history.shot(history.entries[0].id)?.image.width, 1200)
        XCTAssertNotNil(history.thumbnail(history.entries[0]))
        let mode = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("index.json").path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        history.remove(history.entries[0].id)
        XCTAssertEqual(files(), 11)

        // Ausschalten löscht die Dateien, die letzten zehn bleiben im Speicher.
        history.setFolder(nil)
        XCTAssertEqual([history.entries.count, files()], [10, 0])
        XCTAssertNotNil(history.shot(history.entries[9].id))
        history.setFolder(folder)
        XCTAssertEqual(files(), 10)
        history.clear()
        XCTAssertEqual(files(), 0)
    }

    func testHistoryExpiresWithoutNewScreenshotAndStaysOutOfBackups() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = History(folder: folder)
        history.add(textShot("Bald alt"), date: Date(timeIntervalSinceNow: -30 * 24 * 3600 + 1))
        history.add(textShot("Neu"))
        XCTAssertEqual(history.entries.count, 2)
        Thread.sleep(forTimeInterval: 1.1)
        history.removeExpired()
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".png") }.count, 1)
        // Frische URL, sonst antwortet der Zwischenspeicher der alten.
        let values = try URL(fileURLWithPath: folder.path).resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }

    func testSharedFilesAreRemovedAfterADay() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, age) in [("alt.png", 25.0), ("neu.png", 1.0)] {
            let file = folder.appendingPathComponent(name)
            try Data([1]).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age * 3600)], ofItemAtPath: file.path)
        }
        Sharing.cleanUp(olderThan: 24 * 3600, in: folder)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["neu.png"])
    }

    func testScrollCaptureSlowsDownWhilePageStandsStill() {
        XCTAssertEqual([0, 5, 6, 14, 1000].map { ScrollCapture.pause(idle: $0) }, [30, 30, 40, 120, 120])
    }

    func testDockMenuOffersCaptureAndSettings() throws {
        let delegate = AppDelegate()
        let menu = try XCTUnwrap(delegate.applicationDockMenu(.shared))
        let titles = menu.items.map(\.title)
        XCTAssertTrue(titles.first?.hasPrefix("Bereich aufnehmen") == true, "\(titles)")
        for title in ["Tastenkürzel", "Video", "Speicherort ändern …", "Im Dock anzeigen"] { XCTAssertTrue(titles.contains(title), title) }
        XCTAssertFalse(titles.contains("Blitzbild beenden")) // Steht im Dock schon von macOS.
    }

    func testLinks() {
        XCTAssertEqual(RecognizedText.link(in: "Mehr auf https://example.com/a?b=1 lesen")?.absoluteString, "https://example.com/a?b=1")
        XCTAssertEqual(RecognizedText.link(in: "Mehr auf www.example.com/a")?.absoluteString, "https://www.example.com/a")
        XCTAssertEqual(RecognizedText.link(in: "http://example.com")?.absoluteString, "http://example.com")
        XCTAssertEqual(RecognizedText.link(in: "Mail an info@example.com")?.scheme, "mailto")
        XCTAssertNil(RecognizedText.link(in: "file:///etc/passwd"))
        XCTAssertNil(RecognizedText.link(in: "Grüße aus der Straße 42"))
    }

    func testTranslationDirection() {
        let german = TranslationPanel.sourceLanguage(of: "Der schnelle braune Fuchs springt über den faulen Hund")
        let english = TranslationPanel.sourceLanguage(of: "The quick brown fox jumps over the lazy dog")
        XCTAssertEqual([german, english], ["de", "en"])
        XCTAssertEqual([german, english, nil].map(TranslationPanel.defaultTarget), ["en", "de", "de"])
    }

    func testCropRepeatsAreaOnItsScreen() throws {
        let context = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let screen = CGRect(x: 1000, y: -50, width: 100, height: 50)
        let shot = try XCTUnwrap(CapturedScreen.crop(context.makeImage()!, screenFrame: screen, to: CGRect(x: 1080, y: -40, width: 40, height: 20)))
        XCTAssertEqual([shot.image.width, shot.image.height], [40, 40])
        XCTAssertEqual(shot.frame, CGRect(x: 1080, y: -40, width: 20, height: 20))
        XCTAssertNil(CapturedScreen.crop(context.makeImage()!, screenFrame: screen, to: CGRect(x: 0, y: 0, width: 10, height: 10)))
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
