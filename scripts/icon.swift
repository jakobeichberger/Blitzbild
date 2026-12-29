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
        // Eigene Formen: Apple erlaubt SF Symbols nicht in App-Icons.
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: size * x, y: size * y) }
        NSColor.white.set()
        for (x, y, dx, dy) in [(0.25, 0.25, 0.13, 0.13), (0.75, 0.25, -0.13, 0.13), (0.25, 0.75, 0.13, -0.13), (0.75, 0.75, -0.13, -0.13)]
            as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            let corner = NSBezierPath()
            corner.lineWidth = size * 0.045
            corner.lineCapStyle = .round
            corner.move(to: at(x + dx, y))
            corner.appendArc(from: at(x, y), to: at(x, y + dy), radius: size * 0.05)
            corner.line(to: at(x, y + dy))
            corner.stroke()
        }
        let bolt = NSBezierPath()
        bolt.lineJoinStyle = .round
        bolt.lineWidth = size * 0.015
        bolt.move(to: at(0.55, 0.72))
        for (x, y) in [(0.36, 0.47), (0.48, 0.47), (0.44, 0.28), (0.64, 0.54), (0.52, 0.54)] as [(CGFloat, CGFloat)] { bolt.line(to: at(x, y)) }
        bolt.close()
        bolt.fill()
        bolt.stroke()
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
