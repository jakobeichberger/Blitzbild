import AppKit

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Zeigt je Bildschirm ein Fenster mit dem eingefrorenen Bild und meldet das Ergebnis.
@MainActor
final class OverlayController {
    /// `nil` bedeutet abgebrochen.
    typealias Completion = ((action: OverlayAction, image: CGImage, scale: CGFloat)?) -> Void

    private var panels: [NSPanel] = []
    private var views: [OverlayView] = []
    private let completion: Completion

    init(captures: [CapturedScreen], completion: @escaping Completion) {
        self.completion = completion
        for capture in captures {
            let frame = capture.screen.frame
            let panel = OverlayPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.animationBehavior = .none
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.hasShadow = false
            panel.allowsToolTipsWhenApplicationIsInactive = true
            panel.title = "Blitzbild Auswahl"

            let bounds = CGRect(origin: .zero, size: frame.size)
            let background = NSView(frame: bounds)
            background.wantsLayer = true
            background.layer?.contents = capture.image
            background.layer?.contentsGravity = .resize
            let view = OverlayView(frame: bounds, image: capture.image)
            view.onAction = { [weak self, weak view] action in self?.finish(action, view: view) }
            view.onSelectionStarted = { [weak self, weak view] in
                self?.views.filter { $0 !== view }.forEach { $0.clearSelection() }
            }
            background.addSubview(view)
            panel.contentView = background
            panel.setFrame(frame, display: true)
            panels.append(panel)
            views.append(view)
        }
    }

    func show() {
        panels.forEach { $0.orderFrontRegardless() }
        let index = panels.firstIndex { $0.frame.contains(NSEvent.mouseLocation) } ?? 0
        guard panels.indices.contains(index) else { return }
        panels[index].makeKey()
        panels[index].makeFirstResponder(views[index])
        NSCursor.crosshair.set()
    }

    func cancel() { finish(.cancel, view: nil) }

    private func finish(_ action: OverlayAction, view: OverlayView?) {
        guard !panels.isEmpty else { return }
        let image = action == .cancel ? nil : view?.render()
        let scale = view?.scale ?? 1
        panels.forEach { $0.orderOut(nil) }
        panels = []
        NSCursor.arrow.set()
        // Erst nach dem laufenden Tastatur-/Mausereignis freigeben.
        DispatchQueue.main.async { [self] in
            views = []
            completion(image.map { (action, $0, scale) })
        }
    }
}
