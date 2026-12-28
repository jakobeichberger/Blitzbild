import CoreGraphics
import Foundation

/// Setzt überlappende Aufnahmen eines gescrollten Bereichs zu einem langen Bild zusammen.
final class ScrollStitcher {
    enum Step { case added, unchanged, lost }

    /// Darüber wird das Bild für viele Programme unhandlich.
    static let maxHeight = 40_000
    private static let buckets = 32

    private struct Frame {
        let pixels: Data
        /// Je Zeile die mittlere Helligkeit in 32 Spalten.
        let rows: [UInt8]
    }

    private let width: Int, height: Int
    private var last: Frame
    private var canvas: Data
    /// Zeile im letzten Bild, bis zu der das Ergebnis reicht.
    private var contentEnd: Int
    /// Feststehender unterer Rand, etwa eine Eingabeleiste. Kommt erst ganz am Ende dazu.
    private var footer: Int?

    init?(first: CGImage) {
        width = first.width
        height = first.height
        guard let frame = Self.frame(first), height >= 32 else { return nil }
        last = frame
        canvas = frame.pixels
        contentEnd = height
    }

    var resultHeight: Int { canvas.count / (width * 4) + (footer ?? 0) }

    func add(_ image: CGImage) -> Step {
        guard image.width == width, image.height == height, let new = Self.frame(image) else { return .lost }
        let same = (0..<height).map { difference(last, $0, new, $0) <= Self.buckets }
        let top = same.firstIndex(of: false) ?? height
        guard top < height else { return .unchanged }
        let bottom = height - 1 - (same.lastIndex(of: false) ?? 0)
        guard let offset = offset(to: new, region: top..<(height - bottom)) else { return .lost }

        // Leere Zeilen sehen wie ein fester Rand aus, deshalb gilt der kleinste je gemessene.
        let fixed = min(footer ?? bottom, bottom)
        if footer == nil {
            canvas.removeLast(fixed * width * 4)
            contentEnd = height - fixed
        }
        footer = fixed
        let start = contentEnd - offset, end = height - fixed
        last = new
        contentEnd = max(start, end)
        guard start < end else { return .unchanged }
        canvas.append(new.pixels[(max(start, 0) * width * 4)..<(end * width * 4)])
        return .added
    }

    func makeImage() -> CGImage? {
        var data = canvas
        if let footer, footer > 0 { data.append(last.pixels.suffix(footer * width * 4)) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: width, height: data.count / (width * 4), bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Um wie viele Zeilen ist der Inhalt nach oben gewandert? `nil`, wenn nichts eindeutig passt.
    private func offset(to new: Frame, region: Range<Int>) -> Int? {
        let count = region.count, minOverlap = max(12, count / 8)
        guard count > minOverlap + 1 else { return nil }
        // Leere Flächen passen überall. Der Unterschied zählt deshalb im Verhältnis zur Struktur im Bild.
        let n = Self.buckets
        var mean = [Int](repeating: 0, count: n)
        for row in region { for b in 0..<n { mean[b] += Int(last.rows[row * n + b]) } }
        for b in 0..<n { mean[b] /= count }
        var texture = [0]
        for row in region { texture.append(texture.last! + (0..<n).reduce(0) { $0 + abs(Int(last.rows[row * n + $1]) - mean[$1]) }) }
        let average = Double(texture.last!) / Double(count)
        guard average > 0 else { return nil }

        var best: (ratio: Double, offset: Int)?
        for distance in 1..<(count - minOverlap) {
            for offset in [distance, -distance] {
                let overlap = count - distance
                let lastStart = region.lowerBound + max(offset, 0), newStart = region.lowerBound + max(-offset, 0)
                let from = lastStart - region.lowerBound
                let structure = Double(texture[from + overlap] - texture[from]) / Double(overlap)
                guard structure > average * 0.3 else { continue }
                let step = max(1, overlap / 300)
                let limit = (best?.ratio ?? 0.3) * structure
                var sum = 0, rows = 0, row = 0
                while row < overlap {
                    sum += difference(last, lastStart + row, new, newStart + row)
                    rows += 1
                    row += step
                    // Früh aufgeben, wenn es schon sicher schlechter ist.
                    if rows % 32 == 0, Double(sum) > limit * Double((overlap + step - 1) / step) { break }
                }
                guard row >= overlap else { continue }
                let ratio = Double(sum) / Double(rows) / structure
                if ratio < (best.map { $0.ratio * 0.9 } ?? 0.3) { best = (ratio, offset) }
            }
        }
        return best?.offset
    }

    private func difference(_ a: Frame, _ rowA: Int, _ b: Frame, _ rowB: Int) -> Int {
        a.rows.withUnsafeBufferPointer { a in
            b.rows.withUnsafeBufferPointer { b in
                var sum: Int32 = 0
                let i = rowA * Self.buckets, j = rowB * Self.buckets
                for k in 0..<Self.buckets { sum &+= abs(Int32(a[i + k]) &- Int32(b[j + k])) }
                return Int(sum)
            }
        }
    }

    private static func frame(_ image: CGImage) -> Frame? {
        let width = image.width, height = image.height
        guard width >= buckets * 2 else { return nil }
        var pixels = Data(count: width * height * 4)
        var rows = [UInt8](repeating: 0, count: height * buckets)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let bytes = raw.bindMemory(to: UInt8.self)
            // Den rechten Rand auslassen: Dort wandert der Rollbalken.
            let usable = width - max(width / 40, min(32, width / 10)), size = usable / buckets
            for row in 0..<height {
                for bucket in 0..<buckets {
                    var sum = 0, p = (row * width + bucket * size) * 4 + 1
                    for _ in 0..<size {
                        sum += Int(bytes[p])
                        p += 4
                    }
                    rows[row * buckets + bucket] = UInt8(sum / size)
                }
            }
            return true
        }
        return drawn ? Frame(pixels: pixels, rows: rows) : nil
    }
}
