import AppKit

/// Angepinnter Screenshot, der über allen Fenstern schwebt.
@MainActor
final class PinPanel: NSPanel {
    private static var pins: [PinPanel] = []
    private let shot: Shot
    private let onAction: (OverlayAction, Shot) -> Void

    static func show(_ shot: Shot, onAction: @escaping (OverlayAction, Shot) -> Void) {
        let pin = PinPanel(shot: shot, onAction: onAction)
        pins.append(pin)
        pin.orderFrontRegardless()
    }

    static func closeAll() { pins.forEach { $0.dismiss() } }
    static var isEmpty: Bool { pins.isEmpty }

    private init(shot: Shot, onAction: @escaping (OverlayAction, Shot) -> Void) {
        self.shot = shot
        self.onAction = onAction
        super.init(contentRect: CGRect(origin: shot.frame.origin, size: shot.size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .floating
        hasShadow = true
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        title = "Angepinnter Screenshot"
        contentView = PinView(image: shot.image, size: shot.size)
    }

    override var canBecomeKey: Bool { true }

    fileprivate func dismiss() {
        orderOut(nil)
        Self.pins.removeAll { $0 === self }
    }

    fileprivate func zoom(by factor: CGFloat) {
        let ratio = shot.size.height / shot.size.width
        let width = min(max(frame.width * factor, 60), shot.size.width * 4)
        let size = CGSize(width: width, height: width * ratio)
        // Um die Mitte skalieren.
        setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
                        width: size.width, height: size.height), display: true)
    }

    fileprivate func makeMenu() -> NSMenu {
        let menu = NSMenu()
        for (title, selector) in [("Kopieren", #selector(copyShot)), ("Speichern", #selector(saveShot)),
                                  ("An Claude senden", #selector(sendShot)), ("Schließen", #selector(closePin))] {
            menu.addItem(withTitle: title, action: selector, keyEquivalent: "").target = self
        }
        return menu
    }

    @objc private func copyShot() { onAction(.copy, shot) }
    @objc private func saveShot() { onAction(.save, shot) }
    @objc private func sendShot() { onAction(.claude, shot) }
    @objc private func closePin() { dismiss() }
    override func cancelOperation(_ sender: Any?) { dismiss() }
}

private final class PinView: NSView {
    init(image: CGImage, size: CGSize) {
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        layer?.contents = image
        layer?.contentsGravity = .resize
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.controlAccentColor.cgColor
        toolTip = "Ziehen: verschieben · Mausrad: Größe · Doppelklick: schließen"
    }

    required init?(coder: NSCoder) { fatalError() }
    private var pin: PinPanel? { window as? PinPanel }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func menu(for event: NSEvent) -> NSMenu? { pin?.makeMenu() }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { pin?.dismiss() } else { window?.performDrag(with: event) }
    }
    override func scrollWheel(with event: NSEvent) {
        guard event.scrollingDeltaY != 0 else { return }
        pin?.zoom(by: 1 + max(-0.2, min(0.2, event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.005 : 0.05))))
    }
}
