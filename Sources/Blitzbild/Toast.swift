import AppKit

/// Kurze Rückmeldung rechts oben, z. B. „Kopiert“. Ein Klick führt die Aktion aus.
@MainActor
final class Toast {
    private static var panel: NSPanel?

    private final class ClickView: NSVisualEffectView {
        var onClick: (() -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onClick?() }
    }

    static func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    static func show(_ message: String, duration: TimeInterval = 2.5, onClick: (() -> Void)? = nil) {
        panel?.orderOut(nil)
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.sizeToFit()
        let size = CGSize(width: label.frame.width + 28, height: 36)
        let view = ClickView(frame: CGRect(origin: .zero, size: size))
        view.material = .hudWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 10
        view.layer?.masksToBounds = true
        label.setFrameOrigin(CGPoint(x: 14, y: (size.height - label.frame.height) / 2))
        view.addSubview(label)

        let screen = NSScreen.underMouse
        let area = screen?.visibleFrame ?? .zero
        let new = NSPanel(contentRect: CGRect(x: area.maxX - size.width - 12, y: area.maxY - size.height - 8,
                                              width: size.width, height: size.height),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        new.isReleasedWhenClosed = false
        new.hidesOnDeactivate = false
        new.level = .statusBar
        new.isOpaque = false
        new.backgroundColor = .clear
        new.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        new.contentView = view
        view.onClick = { [weak new] in
            new?.orderOut(nil)
            onClick?()
        }
        new.orderFrontRegardless()
        panel = new
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak new] in
            new?.orderOut(nil)
            if panel === new { panel = nil }
        }
    }
}
