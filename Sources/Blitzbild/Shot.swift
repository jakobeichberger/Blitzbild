import AppKit

/// Ein fertiger Screenshot mit seiner Lage auf dem Bildschirm (Cocoa-Koordinaten).
final class Shot {
    let image: CGImage
    let scale: CGFloat
    let frame: CGRect
    /// Schon während der Auswahl begonnene Texterkennung.
    var recognizedText: Task<RecognizedText, Error>?
    lazy var png: Data? = Output.bitmap(image, scale: scale).representation(using: .png, properties: [:])

    init(image: CGImage, scale: CGFloat, frame: CGRect) {
        self.image = image
        self.scale = scale
        self.frame = frame
    }

    var size: CGSize { CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale) }
}

/// Die letzten Screenshots, nur im Arbeitsspeicher: Nach dem Beenden ist nichts davon übrig.
@MainActor
final class History {
    struct Entry {
        let id = UUID()
        let date = Date()
        let png: Data
        let scale: CGFloat
        let frame: CGRect
        let thumbnail: NSImage

        var shot: Shot? {
            NSBitmapImageRep(data: png)?.cgImage.map { Shot(image: $0, scale: scale, frame: frame) }
        }
    }

    static let limit = 10
    private(set) var entries: [Entry] = []

    func add(_ shot: Shot) {
        guard let png = shot.png else { return }
        let factor = min(48 / shot.size.width, 32 / shot.size.height, 1)
        let size = CGSize(width: max(1, shot.size.width * factor), height: max(1, shot.size.height * factor))
        let thumbnail = NSImage(size: size)
        thumbnail.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        NSImage(cgImage: shot.image, size: shot.size).draw(in: CGRect(origin: .zero, size: size))
        thumbnail.unlockFocus()
        entries.insert(Entry(png: png, scale: shot.scale, frame: shot.frame, thumbnail: thumbnail), at: 0)
        entries = Array(entries.prefix(Self.limit))
    }

    func clear() { entries = [] }
}
