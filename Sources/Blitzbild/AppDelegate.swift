import AppKit
import AVFoundation
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private enum Key {
        static let shortcut = "shortcut"
        static let customShortcut = "customShortcut"
        static let systemAudio = "videoSystemAudio"
        static let microphone = "videoMicrophone"
    }

    private let defaults = UserDefaults.standard
    private var statusItem: NSStatusItem!
    private let hotKey = HotKey()
    private let history = History()
    private var overlay: OverlayController?
    private var isCapturing = false
    private var recorder: VideoRecorder?
    private var recordingTimer: Timer?
    private var isTerminating = false

    private var customShortcut: Shortcut? { Shortcut(dictionary: defaults.dictionary(forKey: Key.customShortcut)) }

    private var shortcut: Shortcut? {
        let id = defaults.string(forKey: Key.shortcut) ?? Shortcut.all[0].id
        return id == "custom" ? customShortcut : Shortcut.all.first { $0.id == id }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "Blitzbild"
        if let button = statusItem.button {
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        updateStatusItem()
        hotKey.onPress = { [weak self] in MainActor.assumeIsolated { self?.captureArea() } }
        registerShortcut()
        Sharing.cleanUp()
        TextRecognition.warmUp()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let recorder else { return .terminateNow }
        // Laufendes Video erst sauber abschließen.
        isTerminating = true
        recorder.stop()
        return .terminateLater
    }

    // MARK: Menü

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        if let start = recorder?.startDate {
            let seconds = Int(Date().timeIntervalSince(start))
            button.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: "Videoaufnahme beenden")
            button.contentTintColor = .systemRed
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.title = String(format: " %d:%02d", seconds / 60, seconds % 60)
            button.toolTip = "Klick: Videoaufnahme beenden"
        } else {
            button.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Blitzbild")
            button.contentTintColor = nil
            button.title = ""
            button.toolTip = "Klick: Screenshot · Rechtsklick: Menü"
        }
    }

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

    private func item(_ title: String, _ action: Selector, symbol: String? = nil, checked: Bool = false) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = checked ? .on : .off
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return item
    }

    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.submenu = NSMenu()
        items.forEach { parent.submenu?.addItem($0) }
        return parent
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        if recorder != nil {
            menu.addItem(item("Videoaufnahme beenden", #selector(stopRecording), symbol: "stop.circle"))
        } else {
            menu.addItem(item("Bereich aufnehmen" + (shortcut.map { "  (\($0.title.prefix { $0 != " " }))" } ?? ""),
                              #selector(captureArea), symbol: "camera.viewfinder"))
            menu.addItem(item("Ganzen Bildschirm kopieren", #selector(copyFullScreen), symbol: "display"))
            menu.addItem(item("Text erkennen", #selector(captureText), symbol: "text.viewfinder"))
            menu.addItem(item("Video aufnehmen", #selector(captureVideo), symbol: "record.circle"))
        }
        menu.addItem(.separator())
        menu.addItem(submenu("Verlauf", historyItems()))
        if !PinPanel.isEmpty { menu.addItem(item("Alle angepinnten schließen", #selector(closePins))) }
        menu.addItem(item("Ordner öffnen", #selector(openFolder)))
        menu.addItem(.separator())

        var shortcuts = (Shortcut.all + [customShortcut].compactMap { $0 }).map { option in
            let entry = item(option.title, #selector(chooseShortcut), checked: option == shortcut)
            entry.representedObject = option.id
            return entry
        }
        let none = item("Keines", #selector(chooseShortcut), checked: shortcut == nil)
        none.representedObject = "none"
        shortcuts += [none, .separator(), item("Eigenes festlegen …", #selector(recordShortcut))]
        menu.addItem(submenu("Tastenkürzel", shortcuts))
        menu.addItem(submenu("Ton im Video", [
            item("Ton des Macs", #selector(toggleSystemAudio), checked: defaults.bool(forKey: Key.systemAudio)),
            item("Mikrofon", #selector(toggleMicrophone), checked: defaults.bool(forKey: Key.microphone)),
        ]))
        menu.addItem(item("Erkannten Text hervorheben", #selector(toggleHighlight), checked: OverlayView.highlightsText))
        menu.addItem(item("Speicherort ändern …", #selector(chooseFolder)))
        menu.addItem(item("Bei der Anmeldung starten", #selector(toggleLoginItem),
                          checked: SMAppService.mainApp.status == .enabled))
        menu.addItem(.separator())
        menu.addItem(item("Blitzbild beenden", #selector(quit)))
        return menu
    }

    private func historyItems() -> [NSMenuItem] {
        guard !history.entries.isEmpty else {
            return [NSMenuItem(title: "Noch keine Screenshots", action: nil, keyEquivalent: "")]
        }
        var items: [NSMenuItem] = history.entries.flatMap { entry -> [NSMenuItem] in
            let time = entry.date.formatted(date: .omitted, time: .shortened)
            let copy = item("\(time) kopieren", #selector(copyFromHistory))
            let pin = item("\(time) anpinnen", #selector(pinFromHistory))
            pin.isAlternate = true
            pin.keyEquivalentModifierMask = .option
            for item in [copy, pin] {
                item.image = entry.thumbnail
                item.representedObject = entry.id
            }
            return [copy, pin]
        }
        items += [.separator(), item("Verlauf leeren", #selector(clearHistory))]
        return items
    }

    private func historyShot(_ sender: NSMenuItem) -> Shot? {
        history.entries.first { $0.id == sender.representedObject as? UUID }?.shot
    }

    @objc private func copyFromHistory(_ sender: NSMenuItem) { historyShot(sender).map { perform(.copy, $0) } }
    @objc private func pinFromHistory(_ sender: NSMenuItem) { historyShot(sender).map { perform(.pin, $0) } }
    @objc private func clearHistory() { history.clear() }
    @objc private func closePins() { PinPanel.closeAll() }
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
        defaults.set(sender.representedObject as? String, forKey: Key.shortcut)
        registerShortcut()
    }

    @objc private func recordShortcut() {
        hotKey.register(nil) // Sonst löst das bisherige Kürzel beim Drücken aus.
        if let new = ShortcutRecorder.run() {
            defaults.set(new.dictionary, forKey: Key.customShortcut)
            defaults.set(new.id, forKey: Key.shortcut)
        }
        registerShortcut()
    }

    private func registerShortcut() {
        if !hotKey.register(shortcut) { Toast.show("Das Tastenkürzel ist bereits belegt") }
    }

    @objc private func toggleHighlight() { defaults.set(!OverlayView.highlightsText, forKey: OverlayView.highlightKey) }
    @objc private func toggleSystemAudio() { defaults.set(!defaults.bool(forKey: Key.systemAudio), forKey: Key.systemAudio) }

    @objc private func toggleMicrophone() {
        if defaults.bool(forKey: Key.microphone) { return defaults.set(false, forKey: Key.microphone) }
        Task {
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            defaults.set(granted, forKey: Key.microphone)
            if !granted { Toast.show("Mikrofon ist in den Systemeinstellungen gesperrt", duration: 5) }
        }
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

    @objc private func captureArea() { recorder == nil ? selectArea() : stopRecording() }
    @objc private func captureText() { selectArea(then: .text) }
    @objc private func captureVideo() { selectArea(then: .record) }

    private func selectArea(then instantAction: OverlayAction? = nil) {
        capture(NSScreen.screens) { [weak self] captures in
            guard let self else { return }
            overlay = OverlayController(captures: captures, instantAction: instantAction) { [weak self] result in
                self?.overlay = nil
                if let result { self?.deliver(result.action, result.shot) }
            }
            overlay?.show()
        }
    }

    @objc private func copyFullScreen() {
        guard let screen = NSScreen.underMouse else { return }
        // Kurz warten, bis das Menü ausgeblendet ist.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.capture([screen]) { captures in
                guard let image = captures.first?.image else { return }
                self?.deliver(.copy, Shot(image: image, scale: CGFloat(image.width) / screen.frame.width, frame: screen.frame))
            }
        }
    }

    private func capture(_ screens: [NSScreen], then handle: @escaping @MainActor ([CapturedScreen]) -> Void) {
        guard overlay == nil, !isCapturing else { return }
        guard CGPreflightScreenCaptureAccess() else { return requestPermission() }
        isCapturing = true
        TextRecognition.warmUp() // Falls macOS das Modell inzwischen entladen hat.
        Task { @MainActor in
            defer { isCapturing = false }
            do {
                handle(try await ScreenCapture.capture(screens))
            } catch {
                showError("Der Bildschirm konnte nicht aufgenommen werden", error)
            }
        }
    }

    /// Neue Aufnahme: ausführen und im Verlauf merken.
    private func deliver(_ action: OverlayAction, _ shot: Shot) {
        perform(action, shot)
        switch action {
        case .record, .text, .line: break
        default: history.add(shot)
        }
    }

    private func perform(_ action: OverlayAction, _ shot: Shot) {
        switch action {
        case .copy:
            Toast.show(Output.copy(shot) ? "In die Zwischenablage kopiert" : "Kopieren fehlgeschlagen")
        case .save:
            do {
                showSaved("Gespeichert", try Output.save(shot))
            } catch {
                showError("Der Screenshot konnte nicht gespeichert werden", error)
            }
        case .pin:
            PinPanel.show(shot) { [weak self] in self?.perform($0, $1) }
        case .line(let text):
            Toast.show(Output.copy(text) ? "Zeile kopiert (\(text.count) Zeichen)" : "Kopieren fehlgeschlagen")
        case .text:
            Task { await recognizeText(in: shot) }
        case .claude:
            Sharing.sendToClaude(shot) { [weak self] in self?.showError("Claude konnte den Screenshot nicht öffnen", $0) }
        case .search:
            Sharing.searchImage(shot)
        case .share:
            do {
                let file = try Sharing.temporaryFile(shot)
                if let button = statusItem.button { Sharing.showPicker([file], at: button) }
            } catch {
                showError("Der Screenshot konnte nicht geteilt werden", error)
            }
        case .record:
            Task { await startRecording(shot.frame) }
        case .cancel:
            break
        }
    }

    private func recognizeText(in shot: Shot) async {
        do {
            // Meist liegt der Text schon bereit; der Hinweis erscheint nur, wenn es doch dauert.
            let hint = Task {
                try await Task.sleep(for: .milliseconds(300))
                Toast.show("Text wird erkannt …", duration: 60)
            }
            defer { hint.cancel() }
            let text = try await (shot.recognizedText ?? TextRecognition.start(shot.image)).value.text
            hint.cancel()
            // Ohne Treffer bleibt die Zwischenablage, wie sie war.
            if text.isEmpty { return Toast.show("Kein Text gefunden") }
            Toast.show(Output.copy(text) ? "Text kopiert (\(text.count) Zeichen)" : "Kopieren fehlgeschlagen")
        } catch {
            showError("Der Text konnte nicht erkannt werden", error)
        }
    }

    private func showSaved(_ message: String, _ url: URL) {
        Toast.show("\(message) – klicken zum Anzeigen", duration: 4) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    // MARK: Video

    private func startRecording(_ frame: CGRect) async {
        guard recorder == nil, let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) })
        else { return }
        do {
            let new = VideoRecorder(url: try Output.newFile("Video", "mp4")) { [weak self] in self?.recordingFinished($0) }
            recorder = new
            try await new.start(frame: frame, screen: screen, systemAudio: defaults.bool(forKey: Key.systemAudio),
                                microphone: defaults.bool(forKey: Key.microphone))
            guard recorder === new else { return }
            updateStatusItem()
            recordingTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateStatusItem() }
            }
        } catch {
            recordingFinished(.failure(error))
        }
    }

    @objc private func stopRecording() { recorder?.stop() }

    private func recordingFinished(_ result: Result<URL, Error>) {
        guard recorder != nil else { return }
        recorder = nil
        recordingTimer?.invalidate()
        recordingTimer = nil
        updateStatusItem()
        if isTerminating { return NSApp.reply(toApplicationShouldTerminate: true) }
        switch result {
        case .success(let url): showSaved("Video gespeichert", url)
        case .failure(let error): showError("Die Videoaufnahme ist fehlgeschlagen", error)
        }
    }

    @objc private func screensChanged() { overlay?.cancel() }

    // MARK: Hinweise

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
