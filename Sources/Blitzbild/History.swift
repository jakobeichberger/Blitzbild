import AppKit
import SwiftUI

/// Die letzten Screenshots samt erkanntem Text. Mit Ordner bleiben sie auch nach einem Neustart erhalten.
@MainActor
final class History: ObservableObject {
    struct Entry: Codable, Identifiable {
        let id: UUID
        let date: Date
        let scale: CGFloat
        let frame: CGRect
        var text: String
    }

    static let menuLimit = 10
    static let storedLimit = 200
    static let maxAge: TimeInterval = 30 * 24 * 3600
    static let defaultFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Blitzbild/Verlauf")

    @Published private(set) var entries: [Entry] = []
    private var images: [UUID: Data] = [:]
    /// Nur die zuletzt gezeigten; bei 200 Einträgen wären alle zusammen fast 100 MB.
    private let thumbnails: NSCache<NSUUID, NSImage> = {
        let cache = NSCache<NSUUID, NSImage>()
        cache.countLimit = 40
        return cache
    }()
    private(set) var folder: URL?

    init(folder: URL? = nil) {
        self.folder = folder
        if folder != nil { load() }
    }

    private func file(_ id: UUID) -> URL? { folder?.appendingPathComponent("\(id.uuidString).png") }
    private var index: URL? { folder?.appendingPathComponent("index.json") }

    @discardableResult
    func add(_ shot: Shot, date: Date = Date()) -> UUID? {
        guard let png = shot.png else { return nil }
        let entry = Entry(id: UUID(), date: date, scale: shot.scale, frame: shot.frame, text: "")
        if let file = file(entry.id) {
            do {
                try prepareFolder()
                try write(png, to: file)
            } catch {
                images[entry.id] = png // Notfalls bleibt das Bild bis zum Beenden im Speicher.
            }
        } else {
            images[entry.id] = png
        }
        entries.insert(entry, at: 0)
        prune()
        save()
        return entry.id
    }

    func setText(_ text: String, for id: UUID) {
        guard let position = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[position].text = text
        save()
    }

    func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        discard(id)
        save()
    }

    func clear() {
        let old = entries
        entries = []
        old.forEach { discard($0.id) }
        save()
    }

    /// Schaltet das Speichern um. Beim Ausschalten wird alles Gespeicherte gelöscht, die letzten Bilder bleiben im Arbeitsspeicher.
    func setFolder(_ new: URL?) {
        let kept = entries.prefix(new == nil ? Self.menuLimit : Self.storedLimit).compactMap { entry in png(entry).map { (entry, $0) } }
        entries.forEach { discard($0.id) }
        if let index { try? FileManager.default.removeItem(at: index) }
        folder = new
        entries = kept.map(\.0)
        for (entry, png) in kept {
            if let file = file(entry.id), (try? prepareFolder()) != nil, (try? write(png, to: file)) != nil { continue }
            images[entry.id] = png
        }
        save()
    }

    func shot(_ id: UUID) -> Shot? {
        guard let entry = entries.first(where: { $0.id == id }), let png = png(entry) else { return nil }
        return NSBitmapImageRep(data: png)?.cgImage.map { Shot(image: $0, scale: entry.scale, frame: entry.frame) }
    }

    /// Alle Wörter müssen vorkommen, Groß-/Kleinschreibung und Akzente sind egal.
    func search(_ query: String) -> [Entry] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return entries.filter { entry in words.allSatisfy { entry.text.localizedStandardContains($0) } }
    }

    func thumbnail(_ entry: Entry) -> NSImage? {
        if let known = thumbnails.object(forKey: entry.id as NSUUID) { return known }
        guard let png = png(entry), let source = CGImageSourceCreateWithData(png as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                          kCGImageSourceThumbnailMaxPixelSize: 400] as CFDictionary)
        else { return nil }
        let image = NSImage(cgImage: small, size: CGSize(width: small.width / 2, height: small.height / 2))
        thumbnails.setObject(image, forKey: entry.id as NSUUID)
        return image
    }

    func menuImage(_ entry: Entry) -> NSImage? {
        guard let image = thumbnail(entry)?.copy() as? NSImage else { return nil }
        let factor = min(48 / image.size.width, 32 / image.size.height, 1)
        image.size = CGSize(width: max(1, image.size.width * factor), height: max(1, image.size.height * factor))
        return image
    }

    private func png(_ entry: Entry) -> Data? { images[entry.id] ?? file(entry.id).flatMap { try? Data(contentsOf: $0) } }

    private func discard(_ id: UUID) {
        images[id] = nil
        thumbnails.removeObject(forKey: id as NSUUID)
        if let file = file(id) { try? FileManager.default.removeItem(at: file) }
    }

    /// Löscht, was älter als 30 Tage ist, auch wenn die App wochenlang ohne neuen Screenshot läuft.
    func removeExpired() {
        let count = entries.count
        prune()
        if entries.count != count { save() }
    }

    private func prune() {
        let limit = folder == nil ? Self.menuLimit : Self.storedLimit, oldest = Date().addingTimeInterval(-Self.maxAge)
        let kept = entries.filter { $0.date > oldest }.prefix(limit)
        let ids = Set(kept.map(\.id))
        entries.filter { !ids.contains($0.id) }.forEach { discard($0.id) }
        entries = Array(kept)
    }

    // MARK: Dateien, nur für den eigenen Benutzer lesbar

    private func prepareFolder() throws {
        guard var folder else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // In einer Datensicherung blieben die Bilder länger als 30 Tage liegen.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }

    private func write(_ data: Data, to file: URL) throws {
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    private func save() {
        guard let index, let data = try? JSONEncoder().encode(entries) else { return }
        try? prepareFolder()
        try? write(data, to: index)
    }

    private func load() {
        guard let index, let data = try? Data(contentsOf: index),
              let stored = try? JSONDecoder().decode([Entry].self, from: data) else { return }
        entries = stored.filter { file($0.id).map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
        removeExpired()
        if !entries.isEmpty { try? prepareFolder() } // Ordner früherer Versionen fehlt der Ausschluss aus der Datensicherung.
    }
}

/// Fenster zum Durchsuchen des Verlaufs.
@MainActor
enum HistoryPanel {
    private static var window: NSWindow?

    static func show(_ history: History, onAction: @escaping (OverlayAction, Shot) -> Void) {
        window?.close()
        window = AppWindow.show(title: "Verlauf", size: CGSize(width: 760, height: 540), HistoryView(history: history, onAction: onAction))
    }

    static func close() {
        window?.close()
        window = nil
    }
}

struct HistoryView: View {
    @ObservedObject var history: History
    let onAction: (OverlayAction, Shot) -> Void
    @State var query = ""
    @FocusState private var isSearching: Bool

    var body: some View {
        let found = history.search(query)
        VStack(spacing: 0) {
            TextField("Text in Screenshots suchen", text: $query)
                .textFieldStyle(.roundedBorder).controlSize(.large).focused($isSearching).padding(12)
            if found.isEmpty {
                ContentUnavailableView(query.isEmpty ? "Noch keine Screenshots" : "Nichts gefunden", systemImage: "photo.on.rectangle")
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], spacing: 12) {
                        ForEach(found) { cell($0) }
                    }
                    .padding([.horizontal, .bottom], 12)
                }
            }
        }
        .frame(minWidth: 480, minHeight: 320)
        .onAppear { isSearching = true }
    }

    private func cell(_ entry: History.Entry) -> some View {
        Button { run(.copy, entry) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    if let image = history.thumbnail(entry) { Image(nsImage: image).resizable().scaledToFit() } else { Color.clear }
                }
                .frame(maxWidth: .infinity).frame(height: 120)
                Text(entry.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                Text(entry.text.isEmpty ? " " : entry.text.replacingOccurrences(of: "\n", with: " ")).font(.caption).lineLimit(1)
            }
            .padding(8)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Klick: kopieren · Rechtsklick: mehr")
        .contextMenu {
            Button("Kopieren") { run(.copy, entry) }
            Button("Text kopieren") { run(.text, entry) }
            Button("Speichern") { run(.save, entry) }
            Button("Anpinnen") { run(.pin, entry) }
            Button("An Claude senden") { run(.claude, entry) }
            Divider()
            Button("Löschen", role: .destructive) { history.remove(entry.id) }
        }
    }

    private func run(_ action: OverlayAction, _ entry: History.Entry) {
        if let shot = history.shot(entry.id) { onAction(action, shot) } else { Toast.show("Das Bild ist nicht mehr vorhanden") }
    }
}
