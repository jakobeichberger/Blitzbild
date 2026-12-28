import AppKit

enum Tool: CaseIterable {
    case pen, line, arrow, rectangle, marker, text, step, pixelate

    var symbol: String {
        switch self {
        case .pen: "pencil.tip"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .marker: "highlighter"
        case .text: "textformat"
        case .step: "1.circle"
        case .pixelate: "squareshape.split.3x3"
        }
    }

    var title: String {
        switch self {
        case .pen: "Stift"
        case .line: "Linie"
        case .arrow: "Pfeil"
        case .rectangle: "Rechteck"
        case .marker: "Textmarker"
        case .text: "Text"
        case .step: "Nummerierte Schritte"
        case .pixelate: "Verpixeln"
        }
    }
}

/// Eine Zeichnung auf dem Screenshot. Koordinaten in Punkten, Ursprung oben links.
struct Annotation {
    var tool: Tool
    var color: NSColor
    var width: CGFloat
    var points: [CGPoint]
    var text = ""

    static func font(for width: CGFloat) -> NSFont {
        .systemFont(ofSize: 10 + width * 3, weight: .semibold)
    }

    var rect: CGRect {
        guard let a = points.first, let b = points.last else { return .zero }
        return CGRect(corner: a, opposite: b)
    }

    /// Umriss der Zeichnung für die Markierung beim Bearbeiten.
    var bounds: CGRect {
        guard let first = points.first else { return .null }
        switch tool {
        case .text:
            return CGRect(origin: first, size: (text as NSString).size(withAttributes: [.font: Self.font(for: width)]))
        case .step:
            let radius = 9 + width * 1.5
            return CGRect(x: first.x - radius, y: first.y - radius, width: 2 * radius, height: 2 * radius)
        case .pixelate:
            return rect
        default:
            let box = points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
            let margin = tool == .marker ? width * 2.5 : tool == .arrow ? 4 + width * 1.5 : width / 2
            return box.insetBy(dx: -margin, dy: -margin)
        }
    }

    /// Liegt der Punkt auf der Zeichnung? Beim Rechteck zählt nur der Rahmen.
    func contains(_ p: CGPoint) -> Bool {
        let path: [CGPoint]
        switch tool {
        case .text, .step, .pixelate: return bounds.contains(p)
        case .rectangle:
            let r = rect
            path = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY),
                    CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY)]
        default: path = points.count == 1 ? points + points : points
        }
        let reach = (tool == .marker ? width * 2.5 : width / 2) + 5
        return zip(path, path.dropFirst()).contains { a, b in
            let dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
            let t = length == 0 ? 0 : min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length, 0), 1)
            return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy) <= reach
        }
    }

    func moved(dx: CGFloat, dy: CGFloat) -> Annotation {
        var copy = self
        copy.points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        return copy
    }

    /// Zeichnet in den aktuellen, gespiegelten (flipped) Grafikkontext.
    func draw(over image: CGImage, scale: CGFloat) {
        guard let first = points.first, let last = points.last,
              let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        color.set()
        let path = NSBezierPath()
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        switch tool {
        case .pen, .marker:
            if tool == .marker {
                color.withAlphaComponent(0.4).setStroke()
                path.lineWidth = width * 5
            }
            path.move(to: first)
            if points.count == 1 { path.line(to: first) }
            points.dropFirst().forEach { path.line(to: $0) }
            path.stroke()
        case .line:
            path.move(to: first)
            path.line(to: last)
            path.stroke()
        case .arrow:
            let length = hypot(last.x - first.x, last.y - first.y)
            guard length > 1 else { return }
            let head = min(length, 8 + width * 3)
            let angle = atan2(last.y - first.y, last.x - first.x)
            func back(_ distance: CGFloat, _ offset: CGFloat) -> CGPoint {
                CGPoint(x: last.x - distance * cos(angle + offset), y: last.y - distance * sin(angle + offset))
            }
            path.move(to: first)
            path.line(to: back(head * 0.8, 0))
            path.stroke()
            let tip = NSBezierPath()
            tip.move(to: last)
            tip.line(to: back(head, 0.45))
            tip.line(to: back(head, -0.45))
            tip.close()
            tip.fill()
        case .rectangle:
            path.appendRect(rect)
            path.stroke()
        case .text:
            (text as NSString).draw(at: first, withAttributes: [
                .font: Self.font(for: width), .foregroundColor: color,
            ])
        case .step:
            let radius = 9 + width * 1.5
            let circle = NSBezierPath(ovalIn: CGRect(x: first.x - radius, y: first.y - radius, width: 2 * radius, height: 2 * radius))
            circle.fill()
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: radius * 1.15, weight: .bold), .foregroundColor: color.readableForeground,
            ]
            let size = (text as NSString).size(withAttributes: attributes)
            (text as NSString).draw(at: CGPoint(x: first.x - size.width / 2, y: first.y - size.height / 2), withAttributes: attributes)
        case .pixelate:
            drawPixelated(image: image, scale: scale, context: context)
        }
    }

    private func drawPixelated(image: CGImage, scale: CGFloat, context: CGContext) {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let pixels = CGRect(x: rect.minX * scale, y: rect.minY * scale,
                            width: rect.width * scale, height: rect.height * scale)
            .integral.intersection(bounds)
        guard !pixels.isEmpty, let crop = image.cropping(to: pixels) else { return }
        // Grobe Blöcke, damit sich Text nicht zurückrechnen lässt.
        let block = (12 + width) * scale
        let w = max(1, Int(pixels.width / block)), h = max(1, Int(pixels.height / block))
        guard let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        small.interpolationQuality = .high
        small.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let mosaic = small.makeImage() else { return }
        context.interpolationQuality = .none
        context.drawFlipped(mosaic, in: CGRect(x: pixels.minX / scale, y: pixels.minY / scale,
                                               width: pixels.width / scale, height: pixels.height / scale))
    }
}

enum Renderer {
    /// Schneidet den Bereich in voller Auflösung aus und brennt die Zeichnungen ein.
    static func render(image: CGImage, scale: CGFloat, selection: CGRect, annotations: [Annotation]) -> CGImage? {
        let w = Int((selection.width * scale).rounded()), h = Int((selection.height * scale).rounded())
        guard w > 0, h > 0,
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(h))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -selection.minX, y: -selection.minY)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        context.drawFlipped(image, in: CGRect(x: 0, y: 0, width: CGFloat(image.width) / scale,
                                              height: CGFloat(image.height) / scale))
        annotations.forEach { $0.draw(over: image, scale: scale) }
        return context.makeImage()
    }
}

extension NSColor {
    /// Schwarz oder Weiß, je nachdem, was auf dieser Farbe besser lesbar ist.
    var readableForeground: NSColor {
        guard let c = usingColorSpace(.sRGB) else { return .white }
        return 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent > 0.6 ? .black : .white
    }
}

extension CGRect {
    init(corner a: CGPoint, opposite b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}

extension CGContext {
    /// Zeichnet ein Bild aufrecht in einen Kontext mit Ursprung oben links.
    func drawFlipped(_ image: CGImage, in rect: CGRect) {
        saveGState()
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: rect.size))
        restoreGState()
    }
}
