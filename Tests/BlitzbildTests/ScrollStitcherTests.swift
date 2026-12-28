import AppKit
import XCTest
@testable import Blitzbild

final class ScrollStitcherTests: XCTestCase {
    private let width = 400, height = 300

    /// Lange Seite mit unregelmäßigem Text und Leerräumen.
    private func page(_ length: Int) -> CGImage {
        let context = CGContext(data: nil, width: width, height: length, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSColor.white.setFill()
        CGRect(x: 0, y: 0, width: width, height: length).fill()
        var y = 5, seed = 7
        while y < length {
            seed = (seed * 1103515245 + 12345) & 0x7fffffff
            let words = String(seed, radix: 36) + " " + String(seed &* 31, radix: 30) + (seed % 3 == 0 ? "" : " Zeile \(y) mit Text")
            (words as NSString).draw(at: CGPoint(x: 10, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: 13)])
            y += seed % 5 == 0 ? 55 : 20
        }
        return context.makeImage()!
    }

    /// Ausschnitt ab `top`, optional mit fester Kopf- und Fußleiste.
    private func view(_ page: CGImage, _ top: Int, bars: Bool = false) -> CGImage {
        let crop = page.cropping(to: CGRect(x: 0, y: top, width: width, height: height))!
        guard bars else { return crop }
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.2, green: 0.3, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: height - 40, width: width, height: 40))
        context.setFillColor(CGColor(red: 0.8, green: 0.2, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: 30))
        return context.makeImage()!
    }

    private func pixels(_ image: CGImage) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        CGContext(data: &data, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            .draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return data
    }

    func testRebuildsPageWithPausesAndScrollingBack() throws {
        let page = page(1500)
        let stitcher = try XCTUnwrap(ScrollStitcher(first: view(page, 0)))
        XCTAssertEqual(stitcher.add(view(page, 0)), .unchanged)
        for top in [3, 60, 200, 390, 300, 250, 420, 640, 800, 1001, 1200] { XCTAssertNotEqual(stitcher.add(view(page, top)), .lost, "\(top)") }
        let result = try XCTUnwrap(stitcher.makeImage())
        XCTAssertEqual(result.height, 1500)
        XCTAssertEqual(pixels(result), pixels(page))
    }

    func testFixedBarsAppearOnce() throws {
        let page = page(1200)
        let stitcher = try XCTUnwrap(ScrollStitcher(first: view(page, 0, bars: true)))
        for top in [50, 170, 300, 420, 555, 700, 850, 900] { XCTAssertEqual(stitcher.add(view(page, top, bars: true)), .added, "\(top)") }
        let result = try XCTUnwrap(stitcher.makeImage())
        XCTAssertEqual(result.height, 1200)
        let middle = CGRect(x: 0, y: 40, width: width, height: 1200 - 70)
        XCTAssertEqual(pixels(result.cropping(to: middle)!), pixels(page.cropping(to: middle)!))
        XCTAssertEqual(Array(pixels(result).suffix(4).prefix(3)).map { $0 > 150 }, [true, false, false])
    }

    func testTooFastIsReportedAndRecovers() throws {
        let page = page(1500)
        let stitcher = try XCTUnwrap(ScrollStitcher(first: view(page, 0)))
        XCTAssertEqual(stitcher.add(view(page, 700)), .lost)
        XCTAssertEqual(stitcher.add(view(page, 100)), .added)
        XCTAssertEqual(stitcher.makeImage()?.height, 400)
    }
}
