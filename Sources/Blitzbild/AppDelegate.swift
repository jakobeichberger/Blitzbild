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
        static let clicks = "videoClicks"
        static let repeatShortcut = "repeatShortcut"
        static let lastFrame = "lastFrame"
        static let lastVideo = "lastVideo"
        static let storesHistory = "storesHistory"
        static let showsInDock = "showsInDock"
    }

    private let defaults = UserDefaults.standard
    private var statusItem: NSStatusItem!
    private let hotKey = HotKey()
    private let repeatHotKey = HotKey(id: 2)
    private lazy var history = History(folder: defaults.bool(forKey: Key.storesHistory) ? History.defaultFolder : nil)
    private var overlay: OverlayController?
    private var isCapturing = false
    private var recorder: VideoRecorder?
    private var recordingTimer: Timer?
    private var scrollCapture: ScrollCapture?
    private var countdown: Timer?
    private var countdownSeconds = 0
    private var isTerminating = false
    /// Zuletzt aktives anderes Programm, das nach einem Klick im Dock wieder nach vorn kommt.
    private var previousApp: NSRunningApplication?

    private var customShortcut: Shortcut? { Shortcut(dictionary: defaults.dictionary(forKey: Key.customShortcut)) }

    private var shortcut: Shortcut? {
        let id = defaults.string(forKey: Key.shortcut) ?? Shortcut.all[0].id
        return id == "custom" ? customShortcut : Shortcut.all.first { $0.id == id }
    }

    /// Leeres Wörterbuch bedeutet: kein Kürzel.
    private var repeatShortcut: Shortcut? {
        guard let stored = defaults.dictionary(forKey: Key.repeatShortcut) else { return .repeatDefault }
        return Shortcut(dictionary: stored)
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: [Key.clicks: true, Key.storesHistory: true, Key.showsInDock: true])
        NSApp.setActivationPolicy(defaults.bool(forKey: Key.showsInDock) ? .regular : .accessory)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appDeactivated),
                                                          name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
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
        repeatHotKey.onPress = { [weak self] in MainActor.assumeIsolated { self?.repeatLastArea() } }
        registerShortcut()
        Sharing.cleanUp()
        TextRecognition.warmUp()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Meldet macOS von selbst, auch nach dem Aufwachen; ein eigener Timer ist nicht nötig.
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.history.removeExpired()
                Sharing.cleanUp(olderThan: 24 * 3600)
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let recorder else { return .terminateNow }
        // Laufendes Video erst sauber abschließen.
        isTerminating = true
        recorder.stop()
        return .terminateLater
    }

    // MARK: Dock

    @objc private func appDeactivated(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if let app, app != .current { previousApp = app }
    }

    /// Klick auf das Symbol im Dock, während die App schon läuft.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if recorder != nil || scrollCapture != nil || countdown != nil {
            captureArea()
            return false
        }
        // Der Klick macht Blitzbild aktiv. Ohne eigenes Fenster geht das zurück, sonst landet ⌘V danach im Leeren.
        if let previousApp, !NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) }) {
            NSApp.yieldActivation(to: previousApp)
            previousApp.activate(from: .current)
        }
        // Kurz warten, damit das andere Programm im Bild wieder aktiv aussieht.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.captureArea() }
        return false
    }

    /// Rechtsklick im Dock. „Beenden“ ergänzt macOS selbst.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { makeMenu(forDock: true) }

    @objc private func toggleDock() {
        let shows = !defaults.bool(forKey: Key.showsInDock)
        defaults.set(shows, forKey: Key.showsInDock)
        NSApp.setActivationPolicy(shows ? .regular : .accessory)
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
        } else if scrollCapture != nil {
            button.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Scrollaufnahme fertigstellen")
            button.contentTintColor = .controlAccentColor
            button.title = ""
            button.toolTip = "Klick: Scrollaufnahme fertigstellen"
        } else if countdown != nil {
            button.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "Aufnahme in \(countdownSeconds) Sekunden")
            button.contentTintColor = nil
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.title = " \(countdownSeconds)"
            button.toolTip = "Klick: abbrechen"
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

    /// Sorgt in den Fenstern für ⌘W, ⌘C, ⌘V und Co.
    private func makeMainMenu() -> NSMenu {
        let app = NSMenu(title: "Blitzbild"), file = NSMenu(title: "Ablage"), edit = NSMenu(title: "Bearbeiten")
        let help = NSMenu(title: "Hilfe"), main = NSMenu()
        app.addItem(withTitle: "Über Blitzbild", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Blitzbild ausblenden", action: #selector(NSApplication.hide), keyEquivalent: "h")
        app.addItem(withTitle: "Blitzbild beenden", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        file.addItem(withTitle: "Schließen", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        edit.addItem(withTitle: "Widerrufen", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Ausschneiden", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopieren", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Einsetzen", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Alles auswählen", action: #selector(NSText.selectAll), keyEquivalent: "a")
        help.addItem(withTitle: "Blitzbild-Hilfe", action: #selector(showHelp), keyEquivalent: "?").target = self
        for menu in [app, file, edit, help] {
            main.addItem(withTitle: menu.title, action: nil, keyEquivalent: "").submenu = menu
        }
        NSApp.helpMenu = help
        return main
    }

    private func makeMenu(forDock: Bool = false) -> NSMenu {
        let menu = NSMenu()
        if recorder != nil {
            menu.addItem(item("Videoaufnahme beenden", #selector(stopRecording), symbol: "stop.circle"))
        } else {
            menu.addItem(item("Bereich aufnehmen" + (shortcut.map { "  (\($0.title.prefix { $0 != " " }))" } ?? ""),
                              #selector(captureArea), symbol: "camera.viewfinder"))
            menu.addItem(item("Ganzen Bildschirm kopieren", #selector(copyFullScreen), symbol: "display"))
            let again = item("Letzten Bereich erneut kopieren" + (repeatShortcut.map { "  (\($0.title))" } ?? ""),
                             #selector(repeatLastArea), symbol: "arrow.clockwise")
            if lastFrame == nil { again.action = nil }
            menu.addItem(again)
            menu.addItem(submenu("Mit Verzögerung", [3, 5, 10].map { seconds in
                let entry = item("\(seconds) Sekunden", #selector(startCountdown))
                entry.tag = seconds
                return entry
            }))
            menu.addItem(item("Scrollend aufnehmen", #selector(captureScrolling), symbol: "arrow.up.and.down.text.horizontal"))
            menu.addItem(item("Text erkennen", #selector(captureText), symbol: "text.viewfinder"))
            menu.addItem(item("Text übersetzen", #selector(captureTranslation), symbol: "translate"))
            menu.addItem(item("Video aufnehmen", #selector(captureVideo), symbol: "record.circle"))
        }
        menu.addItem(.separator())
        menu.addItem(submenu("Verlauf", historyItems()))
        menu.addItem(item("Verlauf durchsuchen …", #selector(searchHistory), symbol: "magnifyingglass"))
        if lastVideo != nil { menu.addItem(item("Letztes Video bearbeiten …", #selector(editLastVideo), symbol: "scissors")) }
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
        let again = repeatShortcut
        menu.addItem(submenu("Kürzel für letzten Bereich", [
            item(Shortcut.repeatDefault.title, #selector(resetRepeatShortcut), checked: again == .repeatDefault),
        ] + (again.map { $0 == .repeatDefault ? [] : [item($0.title, #selector(recordRepeatShortcut), checked: true)] } ?? []) + [
            item("Keines", #selector(removeRepeatShortcut), checked: again == nil),
            .separator(), item("Eigenes festlegen …", #selector(recordRepeatShortcut)),
        ]))
        menu.addItem(submenu("Video", [
            item("Mausklicks zeigen", #selector(toggleClicks), checked: defaults.bool(forKey: Key.clicks)),
            item("Ton des Macs", #selector(toggleSystemAudio), checked: defaults.bool(forKey: Key.systemAudio)),
            item("Mikrofon", #selector(toggleMicrophone), checked: defaults.bool(forKey: Key.microphone)),
        ]))
        menu.addItem(item("Text und Codes hervorheben", #selector(toggleHighlight), checked: OverlayView.highlightsText))
        menu.addItem(item("Verlauf dauerhaft speichern", #selector(toggleHistoryStorage), checked: history.folder != nil))
        menu.addItem(item("Speicherort ändern …", #selector(chooseFolder)))
        menu.addItem(item("Bei der Anmeldung starten", #selector(toggleLoginItem),
                          checked: SMAppService.mainApp.status == .enabled))
        menu.addItem(item("Im Dock anzeigen", #selector(toggleDock), checked: defaults.bool(forKey: Key.showsInDock)))
        menu.addItem(.separator())
        menu.addItem(item("Hilfe", #selector(showHelp), symbol: "questionmark.circle"))
        if !forDock {
            menu.addItem(item("Blitzbild beenden", #selector(quit)))
        }
        return menu
    }

    private func historyItems() -> [NSMenuItem] {
        guard !history.entries.isEmpty else {
            return [NSMenuItem(title: "Noch keine Screenshots", action: nil, keyEquivalent: "")]
        }
        var items: [NSMenuItem] = history.entries.prefix(History.menuLimit).flatMap { entry -> [NSMenuItem] in
            let time = entry.date.formatted(date: .omitted, time: .shortened)
            let copy = item("\(time) kopieren", #selector(copyFromHistory))
            let pin = item("\(time) anpinnen", #selector(pinFromHistory))
            pin.isAlternate = true
            pin.keyEquivalentModifierMask = .option
            for item in [copy, pin] {
                item.image = history.menuImage(entry)
                item.representedObject = entry.id
            }
            return [copy, pin]
        }
        items += [.separator(), item("Verlauf leeren", #selector(clearHistory))]
        return items
    }

    private func historyShot(_ sender: NSMenuItem) -> Shot? {
        (sender.representedObject as? UUID).flatMap { history.shot($0) }
    }

    @objc private func copyFromHistory(_ sender: NSMenuItem) { historyShot(sender).map { perform(.copy, $0) } }
    @objc private func pinFromHistory(_ sender: NSMenuItem) { historyShot(sender).map { perform(.pin, $0) } }
    @objc private func clearHistory() {
        if history.folder == nil || confirm("Verlauf leeren?", "Alle \(history.entries.count) gespeicherten Screenshots des Verlaufs werden gelöscht. Selbst gesicherte Dateien bleiben.", "Leeren") {
            history.clear()
        }
    }

    @objc private func searchHistory() { HistoryPanel.show(history) { [weak self] in self?.perform($0, $1) } }

    @objc private func toggleHistoryStorage() {
        if history.folder == nil {
            history.setFolder(History.defaultFolder)
        } else if confirm("Verlauf nicht mehr speichern?", "Der gespeicherte Verlauf wird gelöscht. Die letzten zehn Screenshots bleiben bis zum Beenden verfügbar.", "Löschen") {
            history.setFolder(nil)
        } else { return }
        defaults.set(history.folder != nil, forKey: Key.storesHistory)
    }

    private func confirm(_ title: String, _ text: String, _ action: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: action).hasDestructiveAction = true
        alert.addButton(withTitle: "Abbrechen")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    private var lastVideo: URL? {
        defaults.string(forKey: Key.lastVideo).map { URL(fileURLWithPath: $0) }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    @objc private func editLastVideo() { lastVideo.map(VideoEditor.show) }
    @objc private func toggleClicks() { defaults.set(!defaults.bool(forKey: Key.clicks), forKey: Key.clicks) }

    @objc private func resetRepeatShortcut() {
        defaults.removeObject(forKey: Key.repeatShortcut)
        registerShortcut()
    }

    @objc private func removeRepeatShortcut() {
        defaults.set([String: Any](), forKey: Key.repeatShortcut)
        registerShortcut()
    }

    @objc private func recordRepeatShortcut() {
        hotKey.register(nil)
        repeatHotKey.register(nil)
        if let new = ShortcutRecorder.run() { defaults.set(new.dictionary, forKey: Key.repeatShortcut) }
        registerShortcut()
    }
    @objc private func closePins() { PinPanel.closeAll() }
    @objc private func showHelp() {
        HelpPanel.show(shortcut: shortcut.map { String($0.title.prefix { $0 != " " }) }, repeatShortcut: repeatShortcut?.title)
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
        defaults.set(sender.representedObject as? String, forKey: Key.shortcut)
        registerShortcut()
    }

    @objc private func recordShortcut() {
        hotKey.register(nil) // Sonst löst das bisherige Kürzel beim Drücken aus.
        repeatHotKey.register(nil)
        if let new = ShortcutRecorder.run() {
            defaults.set(new.dictionary, forKey: Key.customShortcut)
            defaults.set(new.id, forKey: Key.shortcut)
        }
        registerShortcut()
    }

    private func registerShortcut() {
        // Erst beide freigeben, falls die Kürzel getauscht wurden.
        hotKey.register(nil)
        repeatHotKey.register(nil)
        let isFree = hotKey.register(shortcut)
        if !repeatHotKey.register(repeatShortcut) || !isFree { Toast.show("Das Tastenkürzel ist bereits belegt") }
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

    @objc private func captureArea() {
        if recorder != nil {
            stopRecording()
        } else if let scrollCapture {
            scrollCapture.finish()
        } else if countdown != nil {
            stopCountdown()
        } else {
            selectArea()
        }
    }

    @objc private func captureScrolling() { selectArea(then: .scroll) }
    @objc private func captureTranslation() { selectArea(then: .translate) }

    /// Zählt in der Menüleiste herunter, damit man vorher etwa ein Menü öffnen kann.
    @objc private func startCountdown(_ sender: NSMenuItem) {
        stopCountdown()
        countdownSeconds = sender.tag
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.countdownSeconds -= 1
                if self.countdownSeconds > 0 { return self.updateStatusItem() }
                self.stopCountdown()
                self.selectArea()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        countdown = timer
        updateStatusItem()
    }

    private func stopCountdown() {
        countdown?.invalidate()
        countdown = nil
        updateStatusItem()
    }

    private var lastFrame: CGRect? {
        defaults.string(forKey: Key.lastFrame).map(NSRectFromString).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Kopiert denselben Ausschnitt noch einmal, ohne Auswahl.
    @objc private func repeatLastArea() {
        guard let frame = lastFrame else { return Toast.show("Noch kein Bereich aufgenommen") }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }) else {
            return Toast.show("Der letzte Bereich liegt auf keinem Bildschirm")
        }
        // Kurz warten, bis das Menü ausgeblendet ist.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.capture([screen]) { captures in
                guard let shot = captures.first?.crop(frame) else { return }
                self?.deliver(.copy, shot)
            }
        }
    }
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
        guard overlay == nil, !isCapturing, scrollCapture == nil else { return }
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
        defaults.set(NSStringFromRect(shot.frame), forKey: Key.lastFrame)
        perform(action, shot)
        switch action {
        case .record, .scroll, .text, .translate, .line, .open: break
        default: remember(shot)
        }
    }

    private func remember(_ shot: Shot) {
        guard let id = history.add(shot) else { return }
        Task {
            // Der Text macht den Verlauf durchsuchbar.
            if let text = try? await (shot.recognizedText ?? TextRecognition.start(shot.image, forArchive: true)).value.text { history.setText(text, for: id) }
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
        case .open(let url):
            NSWorkspace.shared.open(url)
        case .text:
            Task { await recognizeText(in: shot) { Toast.show(Output.copy($0) ? "Text kopiert (\($0.count) Zeichen)" : "Kopieren fehlgeschlagen") } }
        case .translate:
            Task { await recognizeText(in: shot) { TranslationPanel.show($0) } }
        case .scroll:
            startScrolling(shot.frame)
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

    private func recognizeText(in shot: Shot, then handle: (String) -> Void) async {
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
            Toast.hide()
            handle(text)
        } catch {
            showError("Der Text konnte nicht erkannt werden", error)
        }
    }

    private func showSaved(_ message: String, _ url: URL) {
        Toast.show("\(message) – klicken zum Anzeigen", duration: 4) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    private func startScrolling(_ frame: CGRect) {
        guard scrollCapture == nil, recorder == nil, let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) })
        else { return }
        let capture = ScrollCapture(frame: frame, screen: screen) { [weak self] result in
            guard let self else { return }
            scrollCapture = nil
            updateStatusItem()
            switch result {
            case .failure(let error): showError("Die Scrollaufnahme ist fehlgeschlagen", error)
            case .success(let image):
                guard let image else { return }
                let shot = Shot(image: image, scale: screen.backingScaleFactor, frame: frame)
                guard Output.copy(shot) else { return Toast.show("Kopieren fehlgeschlagen") }
                remember(shot)
                Toast.show("Kopiert (\(image.width) × \(image.height)) – klicken zum Speichern", duration: 6) { [weak self] in self?.perform(.save, shot) }
            }
        }
        scrollCapture = capture
        updateStatusItem()
        capture.start()
    }

    // MARK: Video

    private func startRecording(_ frame: CGRect) async {
        guard recorder == nil, let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) })
        else { return }
        do {
            let new = VideoRecorder(url: try Output.newFile("Video", "mp4")) { [weak self] in self?.recordingFinished($0) }
            recorder = new
            try await new.start(frame: frame, screen: screen, systemAudio: defaults.bool(forKey: Key.systemAudio),
                                microphone: defaults.bool(forKey: Key.microphone), clicks: defaults.bool(forKey: Key.clicks))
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
        case .success(let url):
            defaults.set(url.path, forKey: Key.lastVideo)
            Toast.show("Video gespeichert – klicken zum Kürzen oder als GIF", duration: 6) { VideoEditor.show(url) }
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
        alert.informativeText = "Aktiviere Blitzbild unter „Datenschutz & Sicherheit“ bei der Bildschirmaufnahme und starte die App danach neu.\n\nIst Blitzbild dort schon eingeschaltet, gehört der Eintrag zu einer älteren Version: Entferne ihn mit „–“ und erlaube die Aufnahme noch einmal."
        alert.addButton(withTitle: "Einstellungen öffnen")
        alert.addButton(withTitle: "Später")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(ScreenCapture.settingsURL)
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
