import AppKit
import Carbon.HIToolbox

/// Dialog, der die nächste Tastenkombination aufzeichnet.
@MainActor
enum ShortcutRecorder {
    static func run() -> Shortcut? {
        let alert = NSAlert()
        alert.messageText = "Eigenes Tastenkürzel"
        alert.informativeText = "Drücke die gewünschte Kombination mit ⌘, ⌥ oder ⌃, oder eine F-Taste."
        let field = RecorderField(frame: CGRect(x: 0, y: 0, width: 230, height: 32))
        alert.accessoryView = field
        alert.addButton(withTitle: "Übernehmen")
        alert.addButton(withTitle: "Abbrechen")
        alert.buttons[0].isEnabled = false
        field.onChange = { alert.buttons[0].isEnabled = true }
        alert.window.initialFirstResponder = field
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn ? field.shortcut : nil
    }
}

final class RecorderField: NSView {
    private(set) var shortcut: Shortcut? { didSet { needsDisplay = true } }
    var onChange: () -> Void = {}

    override var acceptsFirstResponder: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { record(event) }
    override func keyDown(with event: NSEvent) { if !record(event) { super.keyDown(with: event) } }

    private func record(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, let new = Shortcut(event: event) else { return false }
        shortcut = new
        onChange()
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
        NSColor.controlBackgroundColor.setFill()
        box.fill()
        NSColor.controlAccentColor.setStroke()
        box.stroke()
        let text = (shortcut?.title ?? "Tasten drücken …") as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .medium),
            .foregroundColor: shortcut == nil ? NSColor.secondaryLabelColor : NSColor.labelColor,
        ]
        let size = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attributes)
    }
}

extension Shortcut {
    private static let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                                       kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19]

    /// `nil`, wenn die Taste ohne ⌘, ⌥ oder ⌃ beim Tippen stören würde.
    init?(event: NSEvent) {
        let code = Int(event.keyCode)
        let function = Self.functionKeys.firstIndex(of: code)
        let flags = event.modifierFlags
        guard function != nil || !flags.isDisjoint(with: [.command, .option, .control]) else { return nil }
        var modifiers = 0, title = ""
        for (flag, carbon, symbol) in [(NSEvent.ModifierFlags.control, controlKey, "⌃"), (.option, optionKey, "⌥"),
                                       (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")] where flags.contains(flag) {
            modifiers |= carbon
            title += symbol
        }
        let special = [kVK_Space: "Leertaste", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
                       kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        if let function {
            title += "F\(function + 1)"
        } else if let name = special[code] {
            title += name
        } else {
            guard let key = event.characters(byApplyingModifiers: [])?.uppercased(), !key.isEmpty, code != kVK_Escape else { return nil }
            title += key
        }
        self.init(id: "custom", title: title, keyCode: code, modifiers: modifiers)
    }

    init?(dictionary: [String: Any]?) {
        guard let dictionary, let title = dictionary["title"] as? String, let code = dictionary["keyCode"] as? Int,
              let modifiers = dictionary["modifiers"] as? Int else { return nil }
        self.init(id: "custom", title: title, keyCode: code, modifiers: modifiers)
    }

    var dictionary: [String: Any] { ["title": title, "keyCode": keyCode, "modifiers": modifiers] }
}
