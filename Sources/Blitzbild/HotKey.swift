import AppKit
import Carbon.HIToolbox

struct Shortcut: Equatable {
    let id: String
    let title: String
    let keyCode: Int
    let modifiers: Int

    static let all: [Shortcut] = [
        Shortcut(id: "cmd-shift-2", title: "⇧⌘2", keyCode: kVK_ANSI_2, modifiers: cmdKey | shiftKey),
        Shortcut(id: "cmd-shift-9", title: "⇧⌘9 (wie Lightshot)", keyCode: kVK_ANSI_9, modifiers: cmdKey | shiftKey),
        Shortcut(id: "cmd-opt-s", title: "⌥⌘S", keyCode: kVK_ANSI_S, modifiers: cmdKey | optionKey),
        Shortcut(id: "f13", title: "F13 (Druck-Taste)", keyCode: kVK_F13, modifiers: 0),
    ]
}

extension Shortcut {
    /// Voreinstellung für „Letzten Bereich erneut“.
    static let repeatDefault = Shortcut(id: "repeat", title: "⌥⇧⌘2", keyCode: kVK_ANSI_2, modifiers: cmdKey | shiftKey | optionKey)
}

/// Systemweites Tastenkürzel. Braucht keine Bedienungshilfen-Berechtigung.
final class HotKey {
    var onPress: () -> Void = {}
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let id: UInt32

    init(id: UInt32 = 1) {
        self.id = id
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            let hotKey = Unmanaged<HotKey>.fromOpaque(context!).takeUnretainedValue()
            var pressed = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            guard pressed.id == hotKey.id else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async { hotKey.onPress() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    @discardableResult
    func register(_ shortcut: Shortcut?) -> Bool {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        guard let shortcut else { return true }
        let id = EventHotKeyID(signature: 0x424C_5A42, id: id) // "BLZB"
        return RegisterEventHotKey(UInt32(shortcut.keyCode), UInt32(shortcut.modifiers), id,
                                   GetApplicationEventTarget(), 0, &ref) == noErr
    }
}
