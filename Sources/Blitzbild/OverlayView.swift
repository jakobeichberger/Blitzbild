import AppKit
import Carbon.HIToolbox

enum OverlayAction { case copy, save, cancel }

/// Liegt über dem eingefrorenen Bildschirm: Auswahl aufziehen, anpassen und darauf zeichnen.
final class OverlayView: NSView, NSTextViewDelegate {
    private enum Drag {
        case none
        case selecting(anchor: CGPoint)
        case moving(start: CGPoint, original: CGRect)
        case resizing(dx: Int, dy: Int, original: CGRect)
        case drawing
    }

    static let palette: [(String, NSColor)] = [
        ("Rot", .init(srgbRed: 0.94, green: 0.16, blue: 0.18, alpha: 1)),
        ("Orange", .init(srgbRed: 1, green: 0.58, blue: 0, alpha: 1)),
        ("Gelb", .init(srgbRed: 1, green: 0.86, blue: 0, alpha: 1)),
        ("Grün", .init(srgbRed: 0.16, green: 0.72, blue: 0.3, alpha: 1)),
        ("Blau", .init(srgbRed: 0.05, green: 0.45, blue: 0.95, alpha: 1)),
        ("Schwarz", .init(srgbRed: 0, green: 0, blue: 0, alpha: 1)),
        ("Weiß", .init(srgbRed: 1, green: 1, blue: 1, alpha: 1)),
    ]

    let image: CGImage
    let scale: CGFloat
    var onAction: (OverlayAction) -> Void = { _ in }
    var onSelectionStarted: () -> Void = {}

    private(set) var selection: CGRect?
    private var annotations: [Annotation] = []
    private var redoStack: [Annotation] = []
    private var current: Annotation?
    private var tool: Tool?
    private var color = palette[0].1
    private var lineWidth: CGFloat = 4
    private var drag = Drag.none
    private var textEditor: NSTextView?

    private var toolButtons: [Tool: ToolbarButton] = [:]
    private var colorButton: ToolbarButton!
    private var toolsBar: Toolbar!
    private var actionsBar: Toolbar!
    private var paletteBar: Toolbar!

    init(frame: CGRect, image: CGImage) {
        self.image = image
        scale = CGFloat(image.width) / frame.width
        super.init(frame: frame)
        buildToolbars()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func render() -> CGImage? {
        commitText()
        guard let selection else { return nil }
        return Renderer.render(image: image, scale: scale, selection: selection, annotations: annotations)
    }

    func clearSelection() {
        textEditor?.removeFromSuperview()
        textEditor = nil
        selection = nil
        annotations = []
        redoStack = []
        refresh()
    }

    // MARK: Leisten

    private func buildToolbars() {
        var buttons: [NSView] = Tool.allCases.map { tool in
            let button = ToolbarButton(symbol: tool.symbol, title: tool.title) { [unowned self] in select(tool) }
            toolButtons[tool] = button
            return button
        }
        colorButton = ToolbarButton(image: ToolbarButton.swatch(color), title: "Farbe") { [unowned self] in
            paletteBar.isHidden.toggle()
        }
        buttons.append(colorButton)
        buttons.append(ToolbarButton(symbol: "arrow.uturn.backward", title: "Rückgängig (⌘Z)") { [unowned self] in undo() })
        toolsBar = Toolbar(buttons: buttons, vertical: true)

        actionsBar = Toolbar(buttons: [
            ToolbarButton(symbol: "doc.on.doc", title: "Kopieren (⌘C)") { [unowned self] in onAction(.copy) },
            ToolbarButton(symbol: "square.and.arrow.down", title: "Speichern (⌘S)") { [unowned self] in onAction(.save) },
            ToolbarButton(symbol: "xmark", title: "Abbrechen (Esc)") { [unowned self] in onAction(.cancel) },
        ], vertical: false)

        paletteBar = Toolbar(buttons: Self.palette.map { name, color in
            ToolbarButton(image: ToolbarButton.swatch(color), title: name) { [unowned self] in
                self.color = color
                colorButton.image = ToolbarButton.swatch(color)
                textEditor?.textColor = color
                textEditor?.insertionPointColor = color
                paletteBar.isHidden = true
            }
        }, vertical: false)

        [toolsBar, actionsBar, paletteBar].forEach {
            $0!.isHidden = true
            addSubview($0!)
        }
    }

    private func select(_ newTool: Tool) {
        commitText()
        tool = tool == newTool ? nil : newTool
        toolButtons.forEach { $1.isActive = $0 == tool }
    }

    private func layoutToolbars() {
        guard let selection, case .none = drag else {
            [toolsBar, actionsBar, paletteBar].forEach { $0!.isHidden = true }
            return
        }
        let gap: CGFloat = 8
        let tools = toolsBar.frame.size, actions = actionsBar.frame.size, colors = paletteBar.frame.size

        var toolsX = selection.maxX + gap
        if toolsX + tools.width > bounds.maxX {
            toolsX = selection.minX - gap - tools.width
            if toolsX < bounds.minX { toolsX = selection.maxX - gap - tools.width }
        }
        let toolsY = min(max(selection.maxY - tools.height, gap), bounds.maxY - tools.height - gap)
        toolsBar.setFrameOrigin(CGPoint(x: toolsX, y: toolsY))

        var actionsY = selection.maxY + gap
        if actionsY + actions.height > bounds.maxY {
            actionsY = selection.minY - gap - actions.height
            if actionsY < bounds.minY { actionsY = selection.maxY - gap - actions.height }
        }
        var actionsX = max(selection.maxX - actions.width, gap)
        let proposed = CGRect(origin: CGPoint(x: actionsX, y: actionsY), size: actions)
        if proposed.insetBy(dx: -2, dy: -2).intersects(toolsBar.frame) {
            let left = toolsX - gap - actions.width
            actionsX = left >= 0 ? left : toolsX + tools.width + gap
        }
        actionsBar.setFrameOrigin(CGPoint(x: actionsX, y: actionsY))

        let colorY = toolsY + colorButton.frame.midY - colors.height / 2
        let colorX = toolsX - gap - colors.width
        paletteBar.setFrameOrigin(CGPoint(x: colorX >= 0 ? colorX : toolsX + tools.width + gap, y: colorY))
        toolsBar.isHidden = false
        actionsBar.isHidden = false
    }

    private func refresh() {
        layoutToolbars()
        needsDisplay = true
    }

    // MARK: Zeichnen

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0, alpha: 0.45).setFill()
        guard let selection else {
            bounds.fill()
            return
        }
        let dim = NSBezierPath(rect: bounds)
        dim.appendRect(selection)
        dim.windingRule = .evenOdd
        dim.fill()

        NSGraphicsContext.saveGraphicsState()
        selection.clip()
        (annotations + [current].compactMap { $0 }).forEach { $0.draw(over: image, scale: scale) }
        NSGraphicsContext.restoreGraphicsState()

        let border = NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5))
        NSColor.white.setStroke()
        border.stroke()
        border.setLineDash([4, 4], count: 2, phase: 0)
        NSColor.black.setStroke()
        border.stroke()
        for handle in handles(of: selection) {
            let square = CGRect(x: handle.point.x - 3, y: handle.point.y - 3, width: 6, height: 6)
            NSColor.white.setFill()
            square.insetBy(dx: -1, dy: -1).fill()
            NSColor.black.setFill()
            square.fill()
        }
        drawSizeLabel(selection)
    }

    private func drawSizeLabel(_ selection: CGRect) {
        let label = "\(Int(selection.width * scale)) × \(Int(selection.height * scale))" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white,
        ]
        let size = label.size(withAttributes: attributes)
        var box = CGRect(x: selection.minX, y: selection.minY - size.height - 12,
                         width: size.width + 12, height: size.height + 6)
        if box.minY < 0 { box.origin = CGPoint(x: selection.minX + 6, y: selection.minY + 6) }
        box.origin.x = min(box.minX, bounds.maxX - box.width)
        NSColor(white: 0, alpha: 0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        label.draw(at: CGPoint(x: box.minX + 6, y: box.minY + 3), withAttributes: attributes)
    }

    // MARK: Maus

    private func handles(of r: CGRect) -> [(point: CGPoint, dx: Int, dy: Int)] {
        [(-1, -1), (1, -1), (-1, 1), (1, 1), (0, -1), (0, 1), (-1, 0), (1, 0)].map { dx, dy in
            (CGPoint(x: r.midX + CGFloat(dx) * r.width / 2, y: r.midY + CGFloat(dy) * r.height / 2), dx, dy)
        }
    }

    private func handle(at point: CGPoint) -> (point: CGPoint, dx: Int, dy: Int)? {
        guard let selection else { return nil }
        return handles(of: selection).first { abs($0.point.x - point.x) <= 7 && abs($0.point.y - point.y) <= 7 }
    }

    /// Mausposition, auf ganze Punkte gerundet und auf den Bildschirm begrenzt.
    private func location(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: min(max(p.x.rounded(), 0), bounds.width), y: min(max(p.y.rounded(), 0), bounds.height))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        paletteBar.isHidden = true
        let wasEditing = textEditor != nil
        commitText()
        let point = location(event)

        if let handle = handle(at: point), let selection {
            drag = .resizing(dx: handle.dx, dy: handle.dy, original: selection)
        } else if let selection, selection.contains(point) {
            switch tool {
            case nil:
                drag = .moving(start: point, original: selection)
            case .text:
                if !wasEditing { beginText(at: point) }
                return
            case let tool?:
                current = Annotation(tool: tool, color: color, width: lineWidth, points: [point])
                drag = .drawing
            }
        } else if tool == nil, annotations.isEmpty {
            onSelectionStarted()
            selection = nil
            drag = .selecting(anchor: point)
        }
        refresh()
    }

    override func mouseDragged(with event: NSEvent) {
        let point = location(event)
        switch drag {
        case .none:
            return
        case .selecting(let anchor):
            selection = CGRect(corner: anchor, opposite: point)
        case .moving(let start, let original):
            move(original, dx: point.x - start.x, dy: point.y - start.y)
        case .resizing(let dx, let dy, let r):
            let fixed = CGPoint(x: dx < 0 ? r.maxX : r.minX, y: dy < 0 ? r.maxY : r.minY)
            let moving = CGPoint(x: dx == 0 ? r.maxX : point.x, y: dy == 0 ? r.maxY : point.y)
            selection = CGRect(corner: fixed, opposite: moving)
        case .drawing:
            guard var annotation = current, let start = annotation.points.first else { return }
            if annotation.tool == .pen || annotation.tool == .marker {
                annotation.points.append(point)
            } else {
                let end = event.modifierFlags.contains(.shift) ? constrained(point, from: start, tool: annotation.tool) : point
                annotation.points = [start, end]
            }
            current = annotation
        }
        refresh()
    }

    override func mouseUp(with event: NSEvent) {
        let finished = drag
        drag = .none
        if let r = selection, r.width < 3 || r.height < 3 {
            // Ein bloßer Klick ist keine Auswahl; beim Anpassen gilt wieder die vorige Größe.
            if case .resizing(_, _, let original) = finished { selection = original } else { selection = nil }
        }
        if case .drawing = finished, let annotation = current {
            if annotation.points.count > 1 || annotation.tool == .pen || annotation.tool == .marker {
                annotations.append(annotation)
                redoStack = []
            }
            current = nil
        }
        refresh()
        if case .selecting = finished, selection != nil, event.modifierFlags.contains(.option) {
            onAction(.copy)
        }
    }

    /// Umschalttaste: Quadrat bzw. Linien in 45°-Schritten.
    private func constrained(_ p: CGPoint, from start: CGPoint, tool: Tool) -> CGPoint {
        let dx = p.x - start.x, dy = p.y - start.y
        if tool == .line || tool == .arrow {
            let angle = (atan2(dy, dx) / (.pi / 4)).rounded() * .pi / 4
            let length = hypot(dx, dy)
            return CGPoint(x: start.x + length * cos(angle), y: start.y + length * sin(angle))
        }
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
    }

    override func scrollWheel(with event: NSEvent) {
        guard tool != nil, event.scrollingDeltaY != 0 else { return }
        let step: CGFloat = event.hasPreciseScrollingDeltas ? 0.1 : 1
        lineWidth = min(max(lineWidth + (event.scrollingDeltaY > 0 ? step : -step), 1), 20)
        textEditor?.font = Annotation.font(for: lineWidth)
        if textEditor != nil { textDidChange(Notification(name: NSText.didChangeNotification)) }
    }

    override func cursorUpdate(with event: NSEvent) { updateCursor(event) }
    override func mouseMoved(with event: NSEvent) { updateCursor(event) }

    private func updateCursor(_ event: NSEvent) {
        let raw = convert(event.locationInWindow, from: nil)
        if [toolsBar, actionsBar, paletteBar].contains(where: { !$0!.isHidden && $0!.frame.contains(raw) }) {
            NSCursor.arrow.set()
        } else if let handle = handle(at: raw) {
            if handle.dx == 0 { NSCursor.resizeUpDown.set() }
            else if handle.dy == 0 { NSCursor.resizeLeftRight.set() }
            else { NSCursor.crosshair.set() }
        } else if let selection, selection.contains(raw) {
            (tool == nil ? NSCursor.openHand : tool == .text ? NSCursor.iBeam : NSCursor.crosshair).set()
        } else {
            NSCursor.crosshair.set()
        }
    }

    private func move(_ r: CGRect, dx: CGFloat, dy: CGFloat) {
        selection = CGRect(x: min(max(r.minX + dx, 0), bounds.width - r.width),
                           y: min(max(r.minY + dy, 0), bounds.height - r.height),
                           width: r.width, height: r.height)
    }

    // MARK: Text

    private func beginText(at point: CGPoint) {
        let editor = NSTextView(frame: CGRect(x: point.x, y: point.y, width: 20, height: 20))
        editor.isRichText = false
        editor.drawsBackground = false
        editor.textContainerInset = .zero
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainer?.widthTracksTextView = false
        editor.textContainer?.size = CGSize(width: 10_000, height: 10_000)
        editor.font = Annotation.font(for: lineWidth)
        editor.textColor = color
        editor.insertionPointColor = color
        editor.delegate = self
        textEditor = editor
        addSubview(editor, positioned: .below, relativeTo: toolsBar)
        textDidChange(Notification(name: NSText.didChangeNotification))
        window?.makeFirstResponder(editor)
    }

    func textDidChange(_ notification: Notification) {
        guard let editor = textEditor, let font = editor.font else { return }
        let size = ((editor.string.isEmpty || editor.string.hasSuffix("\n") ? editor.string + " " : editor.string) as NSString)
            .size(withAttributes: [.font: font])
        editor.setFrameSize(CGSize(width: size.width + 20, height: ceil(size.height) + 4))
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(cancelOperation(_:)) else { return false }
        commitText()
        refresh()
        return true
    }

    private func commitText() {
        guard let editor = textEditor else { return }
        textEditor = nil
        if !editor.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            annotations.append(Annotation(tool: .text, color: color, width: lineWidth,
                                          points: [editor.frame.origin], text: editor.string))
            redoStack = []
        }
        editor.removeFromSuperview()
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    // MARK: Tastatur

    private func undo() {
        commitText()
        if let last = annotations.popLast() { redoStack.append(last) }
        refresh()
    }

    private func redo() {
        if let last = redoStack.popLast() { annotations.append(last) }
        refresh()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags.contains(.command), let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        // Beim Tippen gehören die Bearbeiten-Kürzel dem Textfeld.
        if let editor = textEditor {
            switch key {
            case "c": editor.copy(nil); return true
            case "x": editor.cut(nil); return true
            case "v": editor.pasteAsPlainText(nil); return true
            case "a": editor.selectAll(nil); return true
            default: break
            }
        }
        switch key {
        case "c" where selection != nil: onAction(.copy)
        case "s" where selection != nil: onAction(.save)
        case "x": onAction(.cancel)
        case "a":
            onSelectionStarted()
            selection = bounds
            refresh()
        case "z": flags.contains(.shift) ? redo() : undo()
        default: return false
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        let step: (CGFloat, CGFloat)
        switch Int(event.keyCode) {
        case kVK_Escape: return onAction(.cancel)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if selection != nil { onAction(.copy) }
            return
        case kVK_LeftArrow: step = (-1, 0)
        case kVK_RightArrow: step = (1, 0)
        case kVK_UpArrow: step = (0, -1)
        case kVK_DownArrow: step = (0, 1)
        default: return
        }
        guard let r = selection else { return }
        if event.modifierFlags.contains(.shift) {
            selection = CGRect(x: r.minX, y: r.minY,
                               width: min(max(r.width + step.0, 3), bounds.width - r.minX),
                               height: min(max(r.height + step.1, 3), bounds.height - r.minY))
        } else {
            move(r, dx: step.0, dy: step.1)
        }
        refresh()
    }
}
