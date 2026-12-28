import AppKit
import Carbon.HIToolbox

enum OverlayAction: Equatable {
    case copy, save, pin, text, translate, claude, search, share, scroll, record, cancel
    /// Eine einzelne erkannte Textzeile kopieren.
    case line(String)
    case open(URL)
}

/// Liegt über dem eingefrorenen Bildschirm: Auswahl aufziehen, anpassen und darauf zeichnen.
final class OverlayView: NSView, NSTextViewDelegate {
    private enum Drag {
        case none
        case selecting(anchor: CGPoint)
        case moving(start: CGPoint, original: CGRect)
        case resizing(dx: Int, dy: Int, original: CGRect)
        case drawing
        case movingAnnotation(Int, start: CGPoint, original: [Annotation])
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

    static let colorKey = "drawColor"
    static let widthKey = "drawWidth"
    static let highlightKey = "highlightText"
    static var highlightsText: Bool { UserDefaults.standard.object(forKey: highlightKey) as? Bool ?? true }

    let image: CGImage
    let scale: CGFloat
    let windows: [CGRect]
    /// Wird gleich nach der Auswahl ausgeführt, ohne die Leisten zu zeigen.
    var instantAction: OverlayAction?
    var onAction: (OverlayAction) -> Void = { _ in }
    var onSelectionStarted: () -> Void = {}

    private(set) var selection: CGRect? { didSet { if selection != oldValue { discardText() } } }
    private(set) var annotations: [Annotation] = [] { didSet { discardText() } }
    /// Im Hintergrund erkannter Text zum aktuellen Stand von Auswahl und Zeichnungen.
    private(set) var recognizedText: Task<RecognizedText, Error>?
    /// Erkannte Zeilen in Bildschirmpunkten, zum Hervorheben und Anklicken.
    private(set) var textLines: [RecognizedText.Line] = []
    private(set) var codes: [RecognizedText.Line] = []
    private var linkBar: LinkBar?
    private var hoveredLine: CGRect?
    /// Frühere und zurückgenommene Stände der Zeichnungen.
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    private var selectedAnnotation: Int? { didSet { deleteButton.isEnabled = selectedAnnotation != nil } }
    private var current: Annotation?
    private var tool: Tool?
    private var color: NSColor
    private var lineWidth: CGFloat { didSet { UserDefaults.standard.set(Double(lineWidth), forKey: Self.widthKey) } }
    private var cursor: CGPoint?
    private var hoveredWindow: CGRect?
    private var drag = Drag.none
    private var textEditor: NSTextView?

    private var toolButtons: [Tool: ToolbarButton] = [:]
    private var colorButton: ToolbarButton!
    private var deleteButton: ToolbarButton!
    private var toolsBar: Toolbar!
    private var actionsBar: Toolbar!
    private var paletteBar: Toolbar!

    init(frame: CGRect, image: CGImage, windows: [CGRect] = []) {
        self.image = image
        self.windows = windows
        let saved = UserDefaults.standard.string(forKey: Self.colorKey)
        color = (Self.palette.first { $0.0 == saved } ?? Self.palette[0]).1
        let width = UserDefaults.standard.double(forKey: Self.widthKey)
        lineWidth = width > 0 ? min(max(width, 1), 20) : 4
        scale = CGFloat(image.width) / frame.width
        super.init(frame: frame)
        buildToolbars()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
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

    private func discardText() {
        recognizedText?.cancel()
        recognizedText = nil
        textLines = []
        codes = []
        closeLinkBar()
        hoveredLine = nil
    }

    /// Liest den Text schon vorab, damit er bei ⌘T bereitliegt. Verpixeltes bleibt dabei unlesbar.
    private func prepareText() {
        guard recognizedText == nil, instantAction == nil, textEditor == nil, selection != nil, let image = render() else { return }
        let task = TextRecognition.start(image)
        recognizedText = task
        Task { @MainActor [weak self] in
            guard let result = try? await task.value, let self, recognizedText == task, let selection else { return }
            let toView = { [scale] (line: RecognizedText.Line) in
                let rect = CGRect(x: selection.minX + line.rect.minX / scale, y: selection.minY + line.rect.minY / scale,
                                  width: line.rect.width / scale, height: line.rect.height / scale)
                return RecognizedText.Line(text: line.text, rect: rect.insetBy(dx: -3, dy: -2).intersection(selection))
            }
            textLines = result.lines.map(toView)
            codes = result.codes.map(toView)
            needsDisplay = true
        }
    }

    /// Nur ohne Werkzeug, damit die Markierung beim Zeichnen nicht stört.
    private func textLine(at point: CGPoint) -> RecognizedText.Line? {
        showsTextLines ? (codes + textLines).first { $0.rect.contains(point) } : nil
    }

    private var showsTextLines: Bool { tool == nil && textEditor == nil && Self.highlightsText }

    private func drawTextLines() {
        guard showsTextLines else { return }
        for (line, isCode) in codes.map({ ($0, true) }) + textLines.map({ ($0, false) }) where !line.rect.isEmpty {
            let path = NSBezierPath(roundedRect: line.rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
            let isHovered = line.rect == hoveredLine
            let color = isCode ? NSColor.systemGreen : .controlAccentColor
            color.withAlphaComponent(isHovered ? 0.4 : 0.18).setFill()
            path.fill()
            color.withAlphaComponent(isHovered ? 1 : 0.55).setStroke()
            path.stroke()
        }
    }

    /// Codes und Zeilen mit Link fragen erst nach, einfache Zeilen werden gleich kopiert.
    private func activate(_ line: RecognizedText.Line) {
        let isCode = codes.contains { $0.rect == line.rect && $0.text == line.text }
        let url = RecognizedText.link(in: line.text)
        guard isCode || url != nil else { return onAction(.line(line.text)) }
        var buttons: [ToolbarButton] = []
        if let url {
            buttons.append(ToolbarButton(symbol: "safari", title: "Link öffnen") { [unowned self] in onAction(.open(url)) })
            if !isCode {
                let address = url.absoluteString.replacingOccurrences(of: "mailto:", with: "")
                buttons.append(ToolbarButton(symbol: "link", title: "Link kopieren") { [unowned self] in onAction(.line(address)) })
            }
        }
        buttons.append(ToolbarButton(symbol: "doc.on.doc", title: isCode ? "Inhalt kopieren" : "Zeile kopieren") { [unowned self] in
            onAction(.line(line.text))
        })
        closeLinkBar()
        let bar = LinkBar(text: isCode ? line.text : url?.absoluteString ?? line.text, buttons: buttons)
        let below = line.rect.maxY + 6
        bar.setFrameOrigin(CGPoint(x: min(max(line.rect.minX, 8), bounds.maxX - bar.frame.width - 8),
                                   y: below + bar.frame.height > bounds.maxY ? max(line.rect.minY - 6 - bar.frame.height, 8) : below))
        addSubview(bar)
        linkBar = bar
    }

    private func closeLinkBar() {
        linkBar?.removeFromSuperview()
        linkBar = nil
    }

    func clearSelection() {
        textEditor?.removeFromSuperview()
        textEditor = nil
        selection = nil
        annotations = []
        undoStack = []
        redoStack = []
        selectedAnnotation = nil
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
        deleteButton = ToolbarButton(symbol: "trash", title: "Angeklickte Zeichnung löschen (⌫)") { [unowned self] in deleteSelected() }
        deleteButton.isEnabled = false
        buttons.append(deleteButton)
        toolsBar = Toolbar(buttons: buttons, vertical: true)

        actionsBar = Toolbar(buttons: [
            ToolbarButton(symbol: "doc.on.doc", title: "Kopieren (⌘C)") { [unowned self] in onAction(.copy) },
            ToolbarButton(symbol: "square.and.arrow.down", title: "Speichern (⌘S)") { [unowned self] in onAction(.save) },
            ToolbarButton(symbol: "pin", title: "Anpinnen (⌘P)") { [unowned self] in onAction(.pin) },
            ToolbarButton(symbol: "text.viewfinder", title: "Text erkennen und kopieren (⌘T)") { [unowned self] in onAction(.text) },
            ToolbarButton(symbol: "translate", title: "Text übersetzen (⌘L)") { [unowned self] in onAction(.translate) },
            ToolbarButton(symbol: "sparkles", title: "An Claude senden (⌘E)") { [unowned self] in onAction(.claude) },
            ToolbarButton(symbol: "magnifyingglass", title: "Bildersuche mit Google (⌘G)") { [unowned self] in onAction(.search) },
            ToolbarButton(symbol: "square.and.arrow.up", title: "Teilen …") { [unowned self] in onAction(.share) },
            ToolbarButton(symbol: "arrow.up.and.down.text.horizontal", title: "Scrollend aufnehmen (⌘D)") { [unowned self] in onAction(.scroll) },
            ToolbarButton(symbol: "record.circle", title: "Video aufnehmen (⌘R)") { [unowned self] in onAction(.record) },
            ToolbarButton(symbol: "xmark", title: "Abbrechen (Esc)") { [unowned self] in onAction(.cancel) },
        ], vertical: false)

        paletteBar = Toolbar(buttons: Self.palette.map { name, color in
            ToolbarButton(image: ToolbarButton.swatch(color), title: name) { [unowned self] in
                self.color = color
                UserDefaults.standard.set(name, forKey: Self.colorKey)
                colorButton.image = ToolbarButton.swatch(color)
                textEditor?.textColor = color
                textEditor?.insertionPointColor = color
                if let index = selectedAnnotation {
                    var new = annotations
                    new[index].color = color
                    edit(new)
                    refresh()
                    prepareText()
                }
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
        closeLinkBar()
        selectedAnnotation = nil
        tool = tool == newTool ? nil : newTool
        toolButtons.forEach { $1.isActive = $0 == tool }
        needsDisplay = true
    }

    private func layoutToolbars() {
        guard let selection, instantAction == nil, case .none = drag else {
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
            let dim = NSBezierPath(rect: bounds)
            if let hoveredWindow { dim.appendRect(hoveredWindow) }
            dim.windingRule = .evenOdd
            dim.fill()
            if let hoveredWindow {
                let border = NSBezierPath(rect: hoveredWindow.insetBy(dx: 1, dy: 1))
                border.lineWidth = 2
                NSColor.controlAccentColor.setStroke()
                border.stroke()
            }
            drawLoupe()
            return
        }
        let dim = NSBezierPath(rect: bounds)
        dim.appendRect(selection)
        dim.windingRule = .evenOdd
        dim.fill()

        NSGraphicsContext.saveGraphicsState()
        selection.clip()
        drawTextLines()
        (annotations + [current].compactMap { $0 }).forEach { $0.draw(over: image, scale: scale) }
        NSGraphicsContext.restoreGraphicsState()
        if let index = selectedAnnotation {
            let frame = NSBezierPath(roundedRect: annotations[index].bounds.insetBy(dx: -4, dy: -4), xRadius: 4, yRadius: 4)
            frame.lineWidth = 1.5
            NSColor.white.setStroke()
            frame.stroke()
            frame.setLineDash([4, 3], count: 2, phase: 0)
            NSColor.controlAccentColor.setStroke()
            frame.stroke()
        }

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
        drawLoupe()
    }

    // MARK: Lupe

    private static let loupeSize: CGFloat = 119

    private var showsLoupe: Bool {
        switch drag {
        case .selecting, .resizing: true
        case .none: selection == nil
        default: false
        }
    }

    private func loupeFrame(at point: CGPoint) -> CGRect {
        let size = CGSize(width: Self.loupeSize, height: Self.loupeSize + 22), gap: CGFloat = 22
        return CGRect(x: point.x + gap + size.width > bounds.maxX ? point.x - gap - size.width : point.x + gap,
                      y: point.y + gap + size.height > bounds.maxY ? point.y - gap - size.height : point.y + gap,
                      width: size.width, height: size.height)
    }

    /// Zeigt 17 × 17 Pixel um den Mauszeiger vergrößert, dazu Position und Farbwert.
    private func drawLoupe() {
        guard showsLoupe, let cursor, let context = NSGraphicsContext.current?.cgContext else { return }
        let count = 17, frame = loupeFrame(at: cursor)
        let x = min(Int(cursor.x * scale), image.width - 1), y = min(Int(cursor.y * scale), image.height - 1)
        let area = CGRect(x: frame.minX, y: frame.minY, width: Self.loupeSize, height: Self.loupeSize)
        let cell = Self.loupeSize / CGFloat(count)
        context.saveGState()
        defer { context.restoreGState() }
        NSBezierPath(roundedRect: frame, xRadius: 8, yRadius: 8).addClip()
        NSColor(white: 0.12, alpha: 1).setFill()
        frame.fill()
        let wanted = CGRect(x: x - count / 2, y: y - count / 2, width: count, height: count)
        let pixels = wanted.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        if let crop = image.cropping(to: pixels) {
            context.interpolationQuality = .none
            context.drawFlipped(crop, in: CGRect(x: area.minX + (pixels.minX - wanted.minX) * cell,
                                                 y: area.minY + (pixels.minY - wanted.minY) * cell,
                                                 width: pixels.width * cell, height: pixels.height * cell))
        }
        let center = NSBezierPath(rect: CGRect(x: area.minX + CGFloat(count / 2) * cell, y: area.minY + CGFloat(count / 2) * cell,
                                               width: cell, height: cell))
        NSColor.white.setStroke()
        center.lineWidth = 3
        center.stroke()
        NSColor.black.setStroke()
        center.lineWidth = 1
        center.stroke()
        let outline = NSBezierPath(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        NSColor(white: 0.12, alpha: 1).setStroke()
        outline.lineWidth = 2
        outline.stroke()
        let label = "\(x), \(y)  \(hexColor(x: x, y: y))" as NSString
        label.draw(at: CGPoint(x: frame.minX + 7, y: area.maxY + 4), withAttributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium), .foregroundColor: NSColor.white,
        ])
    }

    func hexColor(x: Int, y: Int) -> String {
        var rgba = [UInt8](repeating: 0, count: 4)
        if let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) {
            CGContext(data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return String(format: "#%02X%02X%02X", rgba[0], rgba[1], rgba[2])
    }

    /// Lupe und Fensterhervorhebung nachführen; neu gezeichnet wird nur, was sich geändert hat.
    func trackCursor(_ point: CGPoint?) {
        let inside = point.flatMap { bounds.contains($0) ? $0 : nil }
        if showsLoupe {
            [cursor, inside].compactMap { $0 }.forEach { setNeedsDisplay(loupeFrame(at: $0).insetBy(dx: -2, dy: -2)) }
        }
        cursor = inside
        let window = selection == nil ? inside.flatMap { p in windows.first { $0.contains(p) } } : nil
        if window != hoveredWindow {
            hoveredWindow = window
            needsDisplay = true
        }
        let line = inside.flatMap { textLine(at: $0) }?.rect
        if line != hoveredLine {
            hoveredLine = line
            needsDisplay = true
        }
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
        closeLinkBar()
        let hit = tool == nil && selection?.contains(point) == true ? annotations.lastIndex { $0.contains(point) } : nil
        selectedAnnotation = nil

        if let handle = handle(at: point), let selection {
            drag = .resizing(dx: handle.dx, dy: handle.dy, original: selection)
        } else if let hit {
            selectedAnnotation = hit
            drag = .movingAnnotation(hit, start: point, original: annotations)
        } else if let selection, selection.contains(point) {
            switch tool {
            case nil:
                drag = .moving(start: point, original: selection)
            case .text:
                if !wasEditing { beginText(at: point) }
                return
            case .step:
                let number = annotations.filter { $0.tool == .step }.count + 1
                edit(annotations + [Annotation(tool: .step, color: color, width: lineWidth, points: [point], text: "\(number)")])
                drag = .none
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
        cursor = point
        switch drag {
        case .none:
            return
        case .selecting(let anchor):
            selection = CGRect(corner: anchor, opposite: point)
        case .movingAnnotation(let index, let start, let original):
            annotations[index] = original[index].moved(dx: point.x - start.x, dy: point.y - start.y)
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
        // Klick ohne Ziehen übernimmt das Fenster unter der Maus.
        if case .selecting(let anchor) = finished, selection == nil {
            selection = windows.first { $0.contains(anchor) }
        }
        hoveredWindow = nil
        if case .movingAnnotation(let index, _, let original) = finished, annotations[index].points != original[index].points {
            undoStack.append(original)
            redoStack = []
        }
        if case .drawing = finished, let annotation = current {
            if annotation.points.count > 1 || annotation.tool == .pen || annotation.tool == .marker {
                edit(annotations + [annotation])
            }
            current = nil
        }
        refresh()
        if case .selecting = finished, selection != nil {
            if let instantAction {
                onAction(instantAction)
            } else if event.modifierFlags.contains(.option) {
                onAction(.copy)
                return
            }
        }
        // Klick ohne Verschieben kopiert die Zeile unter der Maus.
        if case .moving(let start, let original) = finished, original == selection, let line = textLine(at: start) {
            return activate(line)
        }
        prepareText()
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
    override func mouseMoved(with event: NSEvent) {
        trackCursor(convert(event.locationInWindow, from: nil))
        updateCursor(event)
    }
    override func mouseExited(with event: NSEvent) { if case .none = drag { trackCursor(nil) } }

    private func updateCursor(_ event: NSEvent) {
        let raw = convert(event.locationInWindow, from: nil)
        if [toolsBar, actionsBar, paletteBar].contains(where: { !$0!.isHidden && $0!.frame.contains(raw) }) {
            NSCursor.arrow.set()
        } else if linkBar?.frame.contains(raw) == true {
            NSCursor.arrow.set()
        } else if let handle = handle(at: raw) {
            if handle.dx == 0 { NSCursor.resizeUpDown.set() }
            else if handle.dy == 0 { NSCursor.resizeLeftRight.set() }
            else { NSCursor.crosshair.set() }
        } else if let selection, selection.contains(raw) {
            (tool == nil && annotations.contains { $0.contains(raw) } ? NSCursor.openHand : textLine(at: raw) != nil ? NSCursor.pointingHand : tool == nil ? NSCursor.openHand : tool == .text ? NSCursor.iBeam : NSCursor.crosshair).set()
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
            edit(annotations + [Annotation(tool: .text, color: color, width: lineWidth,
                                           points: [editor.frame.origin], text: editor.string)])
        }
        editor.removeFromSuperview()
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    // MARK: Tastatur

    /// Neuer Stand der Zeichnungen, der sich zurücknehmen lässt.
    private func edit(_ new: [Annotation]) {
        undoStack.append(annotations)
        redoStack = []
        annotations = new
    }

    private func deleteSelected() {
        guard let index = selectedAnnotation else { return }
        selectedAnnotation = nil
        var new = annotations
        new.remove(at: index)
        // Schritte bleiben fortlaufend nummeriert.
        for (number, index) in new.indices.filter({ new[$0].tool == .step }).enumerated() { new[index].text = "\(number + 1)" }
        edit(new)
        refresh()
        prepareText()
    }

    private func undo() {
        commitText()
        selectedAnnotation = nil
        if let last = undoStack.popLast() {
            redoStack.append(annotations)
            annotations = last
        }
        refresh()
        prepareText()
    }

    private func redo() {
        selectedAnnotation = nil
        if let last = redoStack.popLast() {
            undoStack.append(annotations)
            annotations = last
        }
        refresh()
        prepareText()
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
        case "p" where selection != nil: onAction(.pin)
        case "t" where selection != nil: onAction(.text)
        case "l" where selection != nil: onAction(.translate)
        case "d" where selection != nil: onAction(.scroll)
        case "e" where selection != nil: onAction(.claude)
        case "g" where selection != nil: onAction(.search)
        case "r" where selection != nil: onAction(.record)
        case "x": onAction(.cancel)
        case "a":
            onSelectionStarted()
            selection = bounds
            refresh()
            if let instantAction { onAction(instantAction) } else { prepareText() }
        case "z": flags.contains(.shift) ? redo() : undo()
        default: return false
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        let step: (CGFloat, CGFloat)
        switch Int(event.keyCode) {
        case kVK_Escape:
            // Erst das Werkzeug weglegen, damit eine Zeichnung nicht versehentlich verloren geht.
            if let tool {
                select(tool)
            } else if linkBar != nil || selectedAnnotation != nil {
                closeLinkBar()
                selectedAnnotation = nil
                needsDisplay = true
            } else {
                onAction(.cancel)
            }
            return
        case kVK_Delete, kVK_ForwardDelete:
            deleteSelected()
            return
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
        if let index = selectedAnnotation {
            var new = annotations
            new[index] = new[index].moved(dx: step.0, dy: step.1)
            edit(new)
        } else if event.modifierFlags.contains(.shift) {
            selection = CGRect(x: r.minX, y: r.minY,
                               width: min(max(r.width + step.0, 3), bounds.width - r.minX),
                               height: min(max(r.height + step.1, 3), bounds.height - r.minY))
        } else {
            move(r, dx: step.0, dy: step.1)
        }
        refresh()
        if !event.isARepeat { prepareText() }
    }
}
