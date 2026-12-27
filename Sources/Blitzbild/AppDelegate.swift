import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let shortcutKey = "shortcut"
    private var statusItem: NSStatusItem!
    private let hotKey = HotKey()
    private var overlay: OverlayController?
    private var isCapturing = false

    private var shortcut: Shortcut? {
        let id = UserDefaults.standard.string(forKey: Self.shortcutKey) ?? Shortcut.all[0].id
        return Shortcut.all.first { $0.id == id }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "Blitzbild"
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Blitzbild")
            button.toolTip = "Klick: Screenshot · Rechtsklick: Menü"
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        hotKey.onPress = { [weak self] in MainActor.assumeIsolated { self?.captureArea() } }
        registerShortcut()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--demo") { runDemo(CommandLine.arguments[index + 1]) }
        #endif
    }

    #if DEBUG
    /// Öffnet die Auswahl auf einem Testbild, ohne den Bildschirm aufzunehmen.
    private func runDemo(_ path: String) {
        guard let screen = NSScreen.main,
              let image = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        present([CapturedScreen(screen: screen, image: image)])
    }
    #endif

    // MARK: Menü

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            statusItem.menu = makeMenu()
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            captureArea()
        }
    }

    private func item(_ title: String, _ action: Selector, checked: Bool = false) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = checked ? .on : .off
        return item
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item("Bereich aufnehmen" + (shortcut.map { "  (\($0.title.prefix { $0 != " " }))" } ?? ""),
                          #selector(captureArea)))
        menu.addItem(item("Ganzen Bildschirm kopieren", #selector(copyFullScreen)))
        menu.addItem(.separator())
        menu.addItem(item("Screenshot-Ordner öffnen", #selector(openFolder)))
        menu.addItem(item("Speicherort ändern …", #selector(chooseFolder)))

        let shortcuts = NSMenu()
        for option in Shortcut.all {
            let entry = item(option.title, #selector(chooseShortcut), checked: option == shortcut)
            entry.representedObject = option.id
            shortcuts.addItem(entry)
        }
        let none = item("Keines", #selector(chooseShortcut), checked: shortcut == nil)
        none.representedObject = "none"
        shortcuts.addItem(none)
        let parent = NSMenuItem(title: "Tastenkürzel", action: nil, keyEquivalent: "")
        parent.submenu = shortcuts
        menu.addItem(parent)

        menu.addItem(item("Bei der Anmeldung starten", #selector(toggleLoginItem),
                          checked: SMAppService.mainApp.status == .enabled))
        menu.addItem(.separator())
        menu.addItem(item("Blitzbild beenden", #selector(quit)))
        return menu
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func openFolder() {
        try? FileManager.default.createDirectory(at: Output.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Output.folder)
    }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = Output.folder
        panel.prompt = "Auswählen"
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url { Output.folder = url }
    }

    @objc private func chooseShortcut(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.representedObject as? String, forKey: Self.shortcutKey)
        registerShortcut()
    }

    private func registerShortcut() {
        if !hotKey.register(shortcut) { Toast.show("Das Tastenkürzel ist bereits belegt") }
    }

    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            showError("Der Autostart konnte nicht geändert werden", error)
        }
    }

    // MARK: Aufnahme

    @objc private func captureArea() {
        capture(NSScreen.screens) { [weak self] captures in self?.present(captures) }
    }

    @objc private func copyFullScreen() {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) else { return }
        // Kurz warten, bis das Menü ausgeblendet ist.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.capture([screen]) { captures in
                guard let shot = captures.first else { return }
                self?.deliver(.copy, shot.image, scale: CGFloat(shot.image.width) / shot.screen.frame.width)
            }
        }
    }

    private func capture(_ screens: [NSScreen], then handle: @escaping @MainActor ([CapturedScreen]) -> Void) {
        guard overlay == nil, !isCapturing else { return }
        guard CGPreflightScreenCaptureAccess() else { return requestPermission() }
        isCapturing = true
        Task { @MainActor in
            defer { isCapturing = false }
            do {
                handle(try await ScreenCapture.capture(screens))
            } catch {
                showError("Der Bildschirm konnte nicht aufgenommen werden", error)
            }
        }
    }

    private func present(_ captures: [CapturedScreen]) {
        guard !captures.isEmpty else { return }
        overlay = OverlayController(captures: captures) { [weak self] result in
            self?.overlay = nil
            if let result { self?.deliver(result.action, result.image, scale: result.scale) }
        }
        overlay?.show()
    }

    private func deliver(_ action: OverlayAction, _ image: CGImage, scale: CGFloat) {
        switch action {
        case .copy:
            Toast.show(Output.copy(image, scale: scale) ? "In die Zwischenablage kopiert" : "Kopieren fehlgeschlagen")
        case .save:
            do {
                let url = try Output.save(image, scale: scale)
                Toast.show("Gespeichert – klicken zum Anzeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            } catch {
                showError("Der Screenshot konnte nicht gespeichert werden", error)
            }
        case .cancel:
            break
        }
    }

    @objc private func screensChanged() { overlay?.cancel() }

    private func requestPermission() {
        // Beim ersten Mal zeigt macOS selbst einen Dialog und trägt die App in die Liste ein.
        if CGRequestScreenCaptureAccess() { return }
        let alert = NSAlert()
        alert.messageText = "Blitzbild darf den Bildschirm noch nicht aufnehmen"
        alert.informativeText = "Aktiviere Blitzbild unter „Datenschutz & Sicherheit“ bei der Bildschirmaufnahme und starte die App danach neu."
        alert.addButton(withTitle: "Einstellungen öffnen")
        alert.addButton(withTitle: "Später")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }

    private func showError(_ title: String, _ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        NSApp.activate()
        alert.runModal()
    }
}
