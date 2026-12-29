import AppKit
import Vision

/// Erkannter Text mit der Lage jeder Zeile im Bild (Pixel, Ursprung oben links).
struct RecognizedText: Sendable {
    struct Line: Sendable {
        var text: String
        var rect: CGRect
    }

    var lines: [Line]
    /// Inhalte von QR- und anderen Codes.
    var codes: [Line] = []
    /// Ohne lesbaren Text zählt der Inhalt der Codes.
    var text: String { (lines.isEmpty ? codes : lines).map(\.text).joined(separator: "\n") }

    /// Erste Webadresse oder E-Mail-Adresse. Andere Schemata werden nie geöffnet, nur kopiert.
    static func link(in text: String) -> URL? {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        return detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)).lazy.compactMap { match -> URL? in
            guard let url = match.url, let range = Range(match.range, in: text) else { return nil }
            // Bei Adressen ohne Schema ergänzt macOS vor Version 27 noch http.
            guard url.scheme == "http", !text[range].lowercased().hasPrefix("http:") else { return url }
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
            parts?.scheme = "https"
            return parts?.url
        }.first { ["http", "https", "mailto"].contains($0.scheme?.lowercased()) }
    }
}

/// Liest Text lokal auf dem Gerät. Läuft im Hintergrund, eine Erkennung nach der anderen.
enum TextRecognition {
    /// Vision übersieht kleine Schrift in großen Bildern, deshalb werden sie in Kacheln gelesen.
    private static let tileCore: CGFloat = 1000
    private static let tileOverlap: CGFloat = 200
    private static let maxSide = tileCore + 2 * tileOverlap
    /// Ab dieser Zeilenhöhe (Pixel) zählt der Durchgang über das ganze, verkleinerte Bild.
    private static let largeText: CGFloat = 60

    private static let queue = DispatchQueue(label: "tech.eichberger.blitzbild.text", qos: .userInitiated)
    /// Für den Verlauf, damit ein langes Bild die nächste Auswahl nicht aufhält.
    private static let archiveQueue = DispatchQueue(label: "tech.eichberger.blitzbild.archive", qos: .utility)

    /// Startet die Erkennung sofort; das Ergebnis hat eine Zeile je erkannter Textzeile.
    static func start(_ image: CGImage, forArchive: Bool = false) -> Task<RecognizedText, Error> {
        Task.detached(priority: .userInitiated) {
            let state = Cancellation()
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    (forArchive ? archiveQueue : queue).async {
                        continuation.resume(with: Result {
                            let codes = try codes(in: image, state)
                            var result = try read(image, state)
                            result.codes = codes
                            return result
                        })
                    }
                }
            } onCancel: { state.cancel() }
        }
    }

    /// macOS lädt das Sprachmodell erst bei der ersten Erkennung, nach einem Update der App dauert das bis zu 40 Sekunden.
    @MainActor static func warmUp() {
        let size = CGSize(width: maxSide, height: 120)
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSColor.white.setFill()
        CGRect(origin: .zero, size: size).fill()
        // Für kurze und lange Zeilen lädt macOS verschiedene Modelle.
        for (y, text) in [(70, "Text"), (20, String(repeating: "Die Texterkennung wird im Hintergrund vorbereitet. ", count: 2))] {
            (text as NSString).draw(at: CGPoint(x: 20, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: 24)])
        }
        NSGraphicsContext.restoreGraphicsState()
        if let image = context.makeImage() { _ = start(image) }
    }

    private final class Cancellation: @unchecked Sendable {
        private let lock = NSLock()
        private var isCancelled = false
        private var request: VNRequest?

        func cancel() {
            lock.withLock {
                isCancelled = true
                request?.cancel()
            }
        }

        func begin(_ new: VNRequest) throws {
            try lock.withLock {
                if isCancelled { throw CancellationError() }
                request = new
            }
        }
    }

    /// Vision hält angeschnittene Bilder gelegentlich für auf dem Kopf stehend und liest dann Unsinn.
    private struct UpsideDown: Error {}

    private struct Piece {
        var text: String
        var rect: CGRect
        /// Bei Zeilen über mehrere Kacheln der Teil in den Kacheln davor.
        var earlier = CGRect.null
    }

    private static func codes(in image: CGImage, _ state: Cancellation) throws -> [RecognizedText.Line] {
        let request = VNDetectBarcodesRequest()
        try state.begin(request)
        try VNImageRequestHandler(cgImage: image).perform([request])
        let width = CGFloat(image.width), height = CGFloat(image.height)
        return (request.results ?? []).compactMap { code in
            guard let text = code.payloadStringValue, !text.isEmpty else { return nil }
            let box = code.boundingBox
            return .init(text: text, rect: CGRect(x: box.minX * width, y: (1 - box.maxY) * height,
                                                  width: box.width * width, height: box.height * height))
        }
    }

    /// Zeilen aus Wörtern mit ihrer Lage im Bild (Pixel, Ursprung oben links).
    private static func lines(in image: CGImage, _ state: Cancellation, checkOrientation: Bool = false) throws -> [[Piece]] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["de-DE", "en-US"]
        request.automaticallyDetectsLanguage = true
        try state.begin(request)
        try VNImageRequestHandler(cgImage: image).perform([request])
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let lines: [[Piece]] = (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return candidate.string.split(separator: " ").map { word in
                let box = (try? candidate.boundingBox(for: word.startIndex..<word.endIndex))?.boundingBox ?? observation.boundingBox
                return Piece(text: String(word), rect: CGRect(x: box.minX * width, y: (1 - box.maxY) * height,
                                                              width: box.width * width, height: box.height * height))
            }
        }
        // Kopfüber gelesen laufen die Wörter von rechts nach links.
        let long = lines.filter { $0.count > 1 }
        if checkOrientation, long.filter({ $0[0].rect.minX > $0[$0.count - 1].rect.minX }).count * 2 > long.count { throw UpsideDown() }
        return lines
    }

    private static func read(_ image: CGImage, _ state: Cancellation) throws -> RecognizedText {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        guard max(width, height) > maxSide else {
            return result(try lines(in: image, state).compactMap(joined))
        }

        // Große Schrift passt womöglich in keine Kachel und kommt aus dem verkleinerten Gesamtbild.
        var large: [Piece] = []
        let factor = maxSide / max(width, height)
        if let small = scaled(image, by: factor) {
            large = try lines(in: small, state).compactMap(joined).map {
                Piece(text: $0.text, rect: $0.rect.applying(CGAffineTransform(scaleX: 1 / factor, y: 1 / factor)))
            }.filter { $0.rect.height >= largeText }
        }

        let columns = Int((width / tileCore).rounded(.up)), rows = Int((height / tileCore).rounded(.up))
        let core = CGSize(width: width / CGFloat(columns), height: height / CGFloat(rows))
        var pieces: [Piece] = [], seen: [Piece] = []
        for row in 0..<rows {
            var rowPieces: [Piece] = []
            for column in 0..<columns {
                let own = CGRect(x: CGFloat(column) * core.width, y: CGFloat(row) * core.height, width: core.width, height: core.height)
                let (tile, tileLines) = try readTile(own, of: image, state)
                let previous = rowPieces.count
                var open = Set(0..<previous)
                for line in tileLines {
                    // Jedes Wort gehört der Kachel, in der seine Mitte liegt; an der Naht gilt es nur einmal.
                    let words = line.map { Piece(text: $0.text, rect: $0.rect.offsetBy(dx: tile.minX, dy: tile.minY)) }.filter { word in
                        let center = CGPoint(x: word.rect.midX, y: word.rect.midY)
                        guard own.insetBy(dx: -4, dy: -4).contains(center), !large.contains(where: { $0.rect.contains(center) }) else { return false }
                        return own.insetBy(dx: 4, dy: 4).contains(center)
                            || !seen.contains { $0.text == word.text && $0.rect.contains(center) }
                    }
                    guard let piece = joined(words) else { continue }
                    seen += words
                    if let index = open.first(where: { continues(rowPieces[$0].rect, piece.rect) }) {
                        open.remove(index)
                        rowPieces[index].text += " " + piece.text
                        rowPieces[index].earlier = rowPieces[index].earlier.union(rowPieces[index].rect)
                        rowPieces[index].rect = piece.rect
                    } else {
                        rowPieces.append(piece)
                    }
                }
            }
            pieces += rowPieces
        }
        for piece in large.sorted(by: { $0.rect.minY < $1.rect.minY }).reversed() {
            pieces.insert(piece, at: pieces.firstIndex { $0.rect.minY > piece.rect.minY } ?? pieces.count)
        }
        return result(pieces)
    }

    private static func result(_ pieces: [Piece]) -> RecognizedText {
        RecognizedText(lines: pieces.map { .init(text: $0.text, rect: $0.earlier.union($0.rect)) })
    }

    /// Liest eine Kachel samt Rand; bei falsch geratener Ausrichtung noch einmal mit anderem Rand.
    private static func readTile(_ own: CGRect, of image: CGImage, _ state: Cancellation) throws -> (CGRect, [[Piece]]) {
        var isRetry = false
        for factor in [1, 0.8, 1.2, 0.6, 1.4] {
            let tile = own.insetBy(dx: -tileOverlap * factor, dy: -tileOverlap * factor).integral
                .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            guard let crop = image.cropping(to: tile) else { break }
            do {
                let found = try lines(in: crop, state, checkOrientation: true)
                // Nach einem Fehlversuch steht fest, dass die Kachel Text enthält.
                if !isRetry || !found.isEmpty { return (tile, found) }
            } catch is UpsideDown {
                isRetry = true
            }
        }
        return (own, [])
    }

    private static func joined(_ words: [Piece]) -> Piece? {
        guard let first = words.first else { return nil }
        return Piece(text: words.map(\.text).joined(separator: " "), rect: words.reduce(first.rect) { $0.union($1.rect) })
    }

    /// Setzt `right` die Zeile `left` aus der Nachbarkachel fort?
    private static func continues(_ left: CGRect, _ right: CGRect) -> Bool {
        let height = min(left.height, right.height), gap = right.minX - left.maxX
        return min(left.maxY, right.maxY) - max(left.minY, right.minY) > height / 2 && gap > -height / 2 && gap < height
    }

    private static func scaled(_ image: CGImage, by factor: CGFloat) -> CGImage? {
        let width = max(1, Int(CGFloat(image.width) * factor)), height = max(1, Int(CGFloat(image.height) * factor))
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.interpolationQuality = .high
        context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }
}
