import AppKit

@MainActor
enum Sharing {
    private static let claudeID = "com.anthropic.claudefordesktop"
    private nonisolated static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Blitzbild-Teilen")

    /// Übergabedateien früherer Sitzungen entfernen.
    static func cleanUp() { try? FileManager.default.removeItem(at: folder) }

    /// Im laufenden Betrieb: Was gerade erst übergeben wurde, liest die andere App vielleicht noch.
    static func cleanUp(olderThan age: TimeInterval, in folder: URL = folder) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files {
            guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  date < Date().addingTimeInterval(-age) else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    static func temporaryFile(_ shot: Shot) throws -> URL { try Output.save(shot, in: folder) }

    /// Öffnet den Screenshot in der Claude-App. Ohne App: claude.ai mit dem Bild in der Zwischenablage.
    static func sendToClaude(_ shot: Shot, onError: @escaping @MainActor (Error) -> Void) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: claudeID) else {
            copyAndOpen(shot, "https://claude.ai/new", hint: "Kopiert – in Claude mit ⌘V einfügen")
            return
        }
        do {
            let file = try temporaryFile(shot)
            NSWorkspace.shared.open([file], withApplicationAt: app, configuration: .init()) { _, error in
                if let error { Task { @MainActor in onError(error) } }
            }
        } catch { onError(error) }
    }

    /// Google bekommt das Bild erst, wenn es dort eingefügt wird.
    static func searchImage(_ shot: Shot) {
        copyAndOpen(shot, "https://www.google.com/?olud", hint: "Kopiert – bei Google mit ⌘V einfügen")
    }

    private static func copyAndOpen(_ shot: Shot, _ address: String, hint: String) {
        guard Output.copy(shot) else { return Toast.show("Kopieren fehlgeschlagen") }
        NSWorkspace.shared.open(URL(string: address)!)
        Toast.show(hint, duration: 6)
    }

    static func showPicker(_ items: [Any], at view: NSView) {
        NSApp.activate()
        NSSharingServicePicker(items: items).show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }
}
