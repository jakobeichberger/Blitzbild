// Erzeugt Resources/AppIcon.icns: swift scripts/icon.swift
import AppKit

let set = FileManager.default.temporaryDirectory.appendingPathComponent("Blitzbild.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let size = CGFloat(points * factor)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let tile = CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: size * 0.1, dy: size * 0.1)
        NSGradient(starting: NSColor(srgbRed: 0.1, green: 0.55, blue: 0.95, alpha: 1),
                   ending: NSColor(srgbRed: 0.05, green: 0.25, blue: 0.65, alpha: 1))!
            .draw(in: NSBezierPath(roundedRect: tile, xRadius: size * 0.18, yRadius: size * 0.18), angle: -90)
        let symbol = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: nil)!
            .withSymbolConfiguration(.init(pointSize: size * 0.42, weight: .medium)
                .applying(.init(paletteColors: [.white])))!
        let s = symbol.size
        symbol.draw(in: CGRect(x: (size - s.width) / 2, y: (size - s.height) / 2, width: s.width, height: s.height))
        let name = "icon_\(points)x\(points)\(factor == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent(name))
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try tool.run()
tool.waitUntilExit()
exit(tool.terminationStatus)
