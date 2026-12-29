import AppKit
import XCTest
@testable import Blitzbild

final class RenderTests: XCTestCase {
    /// 200×100 Pixel (Retina: 100×50 Punkte): oben links rot, sonst blau.
    private func testImage() -> CGImage {
        let context = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 50, width: 100, height: 50))
        return context.makeImage()!
    }

    private func testShot() -> Shot { Shot(image: testImage(), scale: 2, frame: .zero) }

    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [Int] {
        let c = NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y)!
        return [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
    }

    func testCropKeepsRetinaResolutionAndOrientation() throws {
        let result = try XCTUnwrap(Renderer.render(image: testImage(), scale: 2,
                                                   selection: CGRect(x: 40, y: 15, width: 20, height: 20), annotations: []))
        XCTAssertEqual([result.width, result.height], [40, 40])
        XCTAssertEqual(pixel(result, 2, 2), [255, 0, 0])
        XCTAssertEqual(pixel(result, 37, 2), [0, 0, 255])
        XCTAssertEqual(pixel(result, 2, 37), [0, 0, 255])
    }

    func testAnnotationLandsAtItsPosition() throws {
        let line = Annotation(tool: .line, color: NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1), width: 4,
                              points: [CGPoint(x: 60, y: 40), CGPoint(x: 90, y: 40)])
        let result = try XCTUnwrap(Renderer.render(image: testImage(), scale: 2,
                                                   selection: CGRect(x: 50, y: 30, width: 50, height: 20), annotations: [line]))
        XCTAssertEqual(pixel(result, 50, 20), [0, 255, 0])
        XCTAssertEqual(pixel(result, 50, 5), [0, 0, 255])
    }

    func testPixelateMixesContentOnlyInsideItsArea() throws {
        let mosaic = Annotation(tool: .pixelate, color: .red, width: 4,
                                points: [CGPoint(x: 45, y: 5), CGPoint(x: 55, y: 15)])
        let result = try XCTUnwrap(Renderer.render(image: testImage(), scale: 2,
                                                   selection: CGRect(x: 0, y: 0, width: 100, height: 50), annotations: [mosaic]))
        let inside = pixel(result, 100, 20)
        XCTAssertTrue(inside[0] > 60 && inside[2] > 60, "\(inside)")
        XCTAssertEqual(pixel(result, 80, 20), [255, 0, 0])
    }

    func testFolderBookmarkSurvivesRestart() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let resolved = try XCTUnwrap(Output.resolve(XCTUnwrap(Output.bookmark(folder))))
        defer { resolved.stopAccessingSecurityScopedResource() }
        XCTAssertEqual(resolved.resolvingSymlinksInPath().path, folder.resolvingSymlinksInPath().path)
        XCTAssertNil(Output.resolve(Data([1, 2, 3])))
    }

    func testSaveNeverOverwrites() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let date = Date()
        let first = try Output.save(testShot(), in: folder, date: date)
        let second = try Output.save(testShot(), in: folder, date: date)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(NSImage(contentsOf: first)?.size, CGSize(width: 100, height: 50))
    }

    func testCopyProvidesPNG() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        XCTAssertTrue(Output.copy(testShot(), to: pasteboard))
        let data = try XCTUnwrap(pasteboard.data(forType: .png))
        XCTAssertEqual(NSBitmapImageRep(data: data)?.pixelsWide, 200)
    }
}
