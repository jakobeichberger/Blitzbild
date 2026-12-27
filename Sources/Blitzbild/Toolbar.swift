import AppKit

/// Dunkle, abgerundete Leiste, die ihre Knöpfe in einer Reihe oder Spalte anordnet.
final class Toolbar: NSView {
    static let buttonSize: CGFloat = 32
    private static let padding: CGFloat = 4

    init(buttons: [NSView], vertical: Bool) {
        let long = CGFloat(buttons.count) * Self.buttonSize + 2 * Self.padding
        let short = Self.buttonSize + 2 * Self.padding
        super.init(frame: CGRect(x: 0, y: 0, width: vertical ? short : long, height: vertical ? long : short))
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.13, alpha: 0.96).cgColor
        layer?.cornerRadius = 9
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(white: 1, alpha: 0.15).cgColor
        for (index, button) in buttons.enumerated() {
            let offset = Self.padding + CGFloat(index) * Self.buttonSize
            button.frame = CGRect(x: vertical ? Self.padding : offset, y: vertical ? offset : Self.padding,
                                  width: Self.buttonSize, height: Self.buttonSize)
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    // Klicks zwischen den Knöpfen sollen nicht zur Auswahl durchfallen.
    override func mouseDown(with event: NSEvent) {}
}

final class ToolbarButton: NSButton {
    private let handler: () -> Void
    var isActive = false { didSet { updateBackground() } }
    private var isHovered = false { didSet { updateBackground() } }

    init(image: NSImage?, title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(frame: .zero)
        self.image = image
        imagePosition = .imageOnly
        isBordered = false
        contentTintColor = .white
        toolTip = title
        setAccessibilityLabel(title)
        target = self
        action = #selector(run)
        wantsLayer = true
        layer?.cornerRadius = 6
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    convenience init(symbol: String, title: String, handler: @escaping () -> Void) {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
        self.init(image: image, title: title, handler: handler)
    }

    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    @objc private func run() { handler() }

    private func updateBackground() {
        let color: NSColor = isActive ? .controlAccentColor : isHovered ? NSColor(white: 1, alpha: 0.18) : .clear
        layer?.backgroundColor = color.cgColor
    }

    static func swatch(_ color: NSColor) -> NSImage {
        NSImage(size: CGSize(width: 18, height: 18), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
            color.setFill()
            circle.fill()
            NSColor.white.setStroke()
            circle.lineWidth = 1.5
            circle.stroke()
            return true
        }
    }
}
