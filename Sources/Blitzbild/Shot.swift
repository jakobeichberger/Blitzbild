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
