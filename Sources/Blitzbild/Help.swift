import AppKit
import SwiftUI

/// Inhalt der Hilfe. Die beiden systemweiten Kürzel sind einstellbar und kommen deshalb von außen.
struct HelpTopic: Identifiable {
    struct Entry: Identifiable {
        let id = UUID()
        var symbol: String?
        /// Taste oder Mausaktion, sonst leer.
        var keys = ""
        let title: String
        var text = ""

        func matches(_ words: [Substring]) -> Bool {
            let all = "\(keys) \(title) \(text)"
            return words.allSatisfy { all.localizedStandardContains($0) }
        }
    }

    enum Link { case screenRecording, issues }

    let id: String
    let title: String
    let symbol: String
    let intro: String
    let entries: [Entry]
    var links: [Link] = []

    /// Themen mit passenden Einträgen. Steht der Begriff in der Überschrift, bleibt das ganze Thema.
    static func search(_ query: String, in topics: [HelpTopic]) -> [HelpTopic] {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return topics }
        return topics.compactMap { topic in
            if words.allSatisfy({ topic.title.localizedStandardContains($0) }) { return topic }
            let found = topic.entries.filter { $0.matches(words) }
            return found.isEmpty ? nil : HelpTopic(id: topic.id, title: topic.title, symbol: topic.symbol, intro: "", entries: found, links: topic.links)
        }
    }

    static func all(shortcut: String?, repeatShortcut: String?) -> [HelpTopic] {
        [
            HelpTopic(id: "start", title: "Erste Schritte", symbol: "camera.viewfinder",
                      intro: "Aufnehmen, Bereich ziehen, kopieren: Mehr braucht es für einen Screenshot nicht.", entries: [
                Entry(symbol: "camera.viewfinder", keys: shortcut ?? "", title: "Aufnahme starten",
                      text: "Klicke auf das Symbol in der Menüleiste oder im Dock" + (shortcut.map { " oder drücke \($0)." } ?? ". Ein Tastenkürzel legst du im Menü unter „Tastenkürzel“ fest.")),
                Entry(symbol: "rectangle.dashed", title: "Bereich ziehen", text: "Oder klicke auf ein Fenster, um genau dieses auszuwählen."),
                Entry(keys: "⌘C", title: "Kopieren", text: "Danach fügst du das Bild mit ⌘V ein, wo du es brauchst. Mit ⌘S speicherst du es stattdessen als Datei."),
                Entry(keys: "Rechtsklick", title: "Menü öffnen",
                      text: "Ein Rechtsklick auf das Symbol in der Menüleiste oder im Dock zeigt alle Funktionen und Einstellungen."),
            ]),
            HelpTopic(id: "capture", title: "Aufnehmen", symbol: "viewfinder",
                      intro: "Während der Auswahl ist der Bildschirm eingefroren. Die Auswahl lässt sich jederzeit anpassen.", entries: [
                Entry(keys: "Ziehen", title: "Bereich auswählen", text: "Danach verschiebst du ihn mit der Maus oder änderst die Größe an den Griffen."),
                Entry(keys: "Klick", title: "Fenster auswählen"),
                Entry(keys: "⌘A", title: "Ganzen Bildschirm auswählen"),
                Entry(keys: "⌥ Ziehen", title: "Sofort kopieren", text: "Der Bereich wird beim Loslassen ohne weitere Schritte kopiert."),
                Entry(keys: "← → ↑ ↓", title: "Auswahl punktgenau verschieben", text: "Mit ⇧ änderst du stattdessen die Größe."),
                Entry(symbol: "arrow.clockwise", keys: repeatShortcut ?? "", title: "Letzten Bereich erneut kopieren", text: "Nimmt dieselbe Stelle noch einmal auf, ohne Auswahl. Auch im Menü."),
                Entry(keys: "⌘D", title: "Scrollend aufnehmen", text: "Für lange Seiten: Scrolle selbst langsam nach unten und klicke dann auf „Fertig“. Das Bild wird kopiert, ein Klick auf den Hinweis speichert es."),
                Entry(symbol: "timer", title: "Mit Verzögerung", text: "Im Menü wählst du 3, 5 oder 10 Sekunden, um vorher etwa ein Menü zu öffnen. Ein Klick auf das Symbol bricht ab."),
                Entry(keys: "Esc", title: "Abbrechen", text: "Legt zuerst das Werkzeug weg, damit keine Zeichnung versehentlich verloren geht."),
            ]),
            HelpTopic(id: "draw", title: "Markieren", symbol: "pencil.tip.crop.circle",
                      intro: "Wähle ein Werkzeug aus der Leiste neben der Auswahl. Ein zweiter Klick darauf legt es wieder weg.",
                      entries: Tool.allCases.map { Entry(symbol: $0.symbol, title: $0.title, text: $0.help) } + [
                Entry(keys: "Mausrad", title: "Strichstärke oder Schriftgröße ändern", text: "Solange ein Werkzeug gewählt ist."),
                Entry(keys: "⇧ Ziehen", title: "Quadrat oder 45°-Schritte"),
                Entry(keys: "Klick", title: "Zeichnung nachträglich ändern", text: "Lege das Werkzeug mit Esc weg und klicke auf die Zeichnung. Dann kannst du sie verschieben oder umfärben."),
                Entry(keys: "⌫", title: "Angeklickte Zeichnung löschen"),
                Entry(keys: "⌘Z", title: "Rückgängig", text: "Mit ⇧⌘Z wiederholen."),
            ]),
            HelpTopic(id: "text", title: "Text und Codes", symbol: "text.viewfinder",
                      intro: "Blitzbild erkennt Text schon während der Auswahl, direkt auf deinem Mac.", entries: [
                Entry(keys: "⌘T", title: "Ganzen Text kopieren"),
                Entry(keys: "Klick", title: "Einzelne Zeile kopieren", text: "Klicke ohne Werkzeug auf eine hervorgehobene Zeile. Enthält sie einen Link, kannst du ihn öffnen oder kopieren."),
                Entry(symbol: "qrcode", title: "QR- und Strichcodes", text: "Codes sind grün hervorgehoben. Ein Klick zeigt den Inhalt, bevor etwas geöffnet wird."),
                Entry(keys: "⌘L", title: "Übersetzen", text: "Fremde Sprachen ins Deutsche, Deutsch ins Englische. Die Zielsprache lässt sich im Fenster ändern. Fehlende Sprachpakete lädt macOS von Apple."),
                Entry(symbol: "highlighter", title: "Hervorhebung ausschalten", text: "Im Menü unter „Text und Codes hervorheben“."),
            ]),
            HelpTopic(id: "video", title: "Video", symbol: "record.circle",
                      intro: "Nimmt den gewählten Bereich als Video auf und speichert es in deinem Ordner.", entries: [
                Entry(keys: "⌘R", title: "Aufnahme starten"),
                Entry(symbol: "stop.circle", title: "Aufnahme beenden", text: "Klicke auf das rote Symbol in der Menüleiste oder auf das Symbol im Dock" + (shortcut.map { " oder drücke \($0)." } ?? ".")),
                Entry(symbol: "scissors", title: "Kürzen oder als GIF speichern", text: "Klicke auf den Hinweis nach der Aufnahme oder später im Menü auf „Letztes Video bearbeiten …“. Das Original bleibt erhalten."),
                Entry(symbol: "speaker.wave.2", title: "Ton und Mausklicks", text: "Ton des Macs, Mikrofon und sichtbare Mausklicks schaltest du im Menü unter „Video“ ein und aus."),
            ]),
            HelpTopic(id: "share", title: "Speichern und teilen", symbol: "square.and.arrow.up",
                      intro: "Diese Aktionen gelten für die aktuelle Auswahl samt Zeichnungen.", entries: [
                Entry(keys: "⌘C oder ↩", title: "Kopieren"),
                Entry(keys: "⌘S", title: "Als PNG speichern", text: "Den Ordner änderst du im Menü unter „Speicherort ändern …“."),
                Entry(keys: "⌘P", title: "Anpinnen", text: "Das Bild schwebt über allen Fenstern. Ziehen verschiebt es, das Mausrad ändert die Größe, ein Doppelklick schließt es."),
                Entry(keys: "⌘E", title: "An Claude senden", text: "Ohne Claude-App öffnet sich claude.ai, dort fügst du das Bild mit ⌘V ein."),
                Entry(keys: "⌘G", title: "Bildersuche mit Google", text: "Füge das Bild auf der geöffneten Seite mit ⌘V ein."),
                Entry(symbol: "square.and.arrow.up", title: "Teilen", text: "Das Teilen-Symbol in der Leiste öffnet die Auswahl von macOS, zum Beispiel mit AirDrop oder Mail."),
            ]),
            HelpTopic(id: "history", title: "Verlauf", symbol: "clock.arrow.circlepath",
                      intro: "Der Verlauf merkt sich höchstens \(History.storedLimit) Screenshots und \(Int(History.maxAge / 86400)) Tage. Er liegt unverschlüsselt auf deinem Mac.", entries: [
                Entry(symbol: "clock", title: "Letzte Screenshots", text: "Im Menü unter „Verlauf“ kopiert ein Klick das Bild. Mit gedrückter Taste ⌥ wird es angepinnt."),
                Entry(symbol: "magnifyingglass", title: "Verlauf durchsuchen", text: "Findet Screenshots nach dem Text, der darauf steht. Ein Rechtsklick auf ein Bild zeigt weitere Aktionen."),
                Entry(symbol: "trash", title: "Löschen oder abschalten", text: "„Verlauf leeren“ löscht alle Einträge. Ohne „Verlauf dauerhaft speichern“ bleiben Screenshots nur bis zum Beenden."),
            ]),
            HelpTopic(id: "problems", title: "Probleme lösen", symbol: "wrench.and.screwdriver",
                      intro: "Meist hilft einer dieser Schritte.", entries: [
                Entry(symbol: "lock.shield", title: "Blitzbild darf den Bildschirm nicht aufnehmen",
                      text: "Erlaube die Bildschirmaufnahme in den Systemeinstellungen unter „Datenschutz & Sicherheit“ und starte Blitzbild neu. Ist Blitzbild dort schon eingeschaltet, entferne den Eintrag mit „–“ und erlaube die Aufnahme noch einmal."),
                Entry(symbol: "keyboard", title: "Das Tastenkürzel reagiert nicht", text: "Vermutlich nutzt es schon ein anderes Programm. Wähle im Menü unter „Tastenkürzel“ ein anderes oder lege ein eigenes fest."),
                Entry(symbol: "menubar.rectangle", title: "Das Symbol in der Menüleiste fehlt", text: "Bei wenig Platz blendet macOS Symbole aus. Über das Symbol im Dock erreichst du dasselbe Menü."),
                Entry(symbol: "arrow.up.and.down", title: "Die Scrollaufnahme meldet „Zu schnell“", text: "Scrolle ein Stück zurück und dann langsamer weiter."),
                Entry(symbol: "mic.slash", title: "Das Video hat keinen Ton", text: "Schalte im Menü unter „Video“ den Ton des Macs oder das Mikrofon ein. Das Mikrofon braucht außerdem die Freigabe in den Systemeinstellungen."),
            ], links: [.screenRecording, .issues]),
        ]
    }
}

private extension Tool {
    var help: String {
        switch self {
        case .pen: "Freihand zeichnen."
        case .line, .arrow, .rectangle: ""
        case .marker: "Stellen durchscheinend hervorheben."
        case .text: "Klicke an die gewünschte Stelle und tippe. Esc beendet die Eingabe."
        case .step: "Jeder Klick setzt die nächste Nummer."
        case .pixelate: "Macht Kennwörter und andere private Stellen unkenntlich."
        }
    }
}

@MainActor
enum HelpPanel {
    private static var window: NSWindow?

    static func show(shortcut: String?, repeatShortcut: String?) {
        window?.close()
        window = AppWindow.show(title: "Blitzbild-Hilfe", size: CGSize(width: 780, height: 560),
                                HelpView(topics: HelpTopic.all(shortcut: shortcut, repeatShortcut: repeatShortcut)))
    }
}

struct HelpView: View {
    let topics: [HelpTopic]
    @State var selection: String? = "start"
    @State var query = ""

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Bei der Suche ist kein Thema gewählt; ein Klick auf eines beendet sie.
    private var sidebarSelection: Binding<String?> {
        Binding(get: { isSearching ? nil : selection }, set: { new in
            guard let new else { return }
            selection = new
            query = ""
        })
    }

    private var shown: [HelpTopic] {
        isSearching ? HelpTopic.search(query, in: topics) : topics.filter { $0.id == selection }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                TextField("Hilfe durchsuchen", text: $query).textFieldStyle(.roundedBorder).padding(12)
                List(topics, selection: sidebarSelection) { Label($0.title, systemImage: $0.symbol) }
                    .listStyle(.sidebar)
                    .scrollContentBackground(.hidden)
            }
            .frame(width: 210)
            .background(.quaternary.opacity(0.4))
            Divider()
            if shown.isEmpty {
                ContentUnavailableView("Nichts gefunden", systemImage: "magnifyingglass", description: Text("Versuche es mit einem anderen Begriff."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) { ForEach(shown) { section($0) } }
                        .padding(24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(isSearching ? "search" : selection) // Neues Thema beginnt wieder oben.
            }
        }
        .frame(minWidth: 620, minHeight: 400)
    }

    private func section(_ topic: HelpTopic) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(topic.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if !topic.intro.isEmpty { Text(topic.intro).foregroundStyle(.secondary) }
            ForEach(topic.entries) { row($0) }
            if !topic.links.isEmpty {
                HStack { ForEach(topic.links, id: \.self) { button($0) } }.padding(.top, 4)
            }
        }
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ entry: HelpTopic.Entry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Group {
                if !entry.keys.isEmpty {
                    Text(entry.keys).font(.callout.weight(.medium)).lineLimit(1).fixedSize()
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                } else if let symbol = entry.symbol {
                    Image(systemName: symbol).foregroundStyle(.tint).accessibilityHidden(true)
                }
            }
            .frame(width: 92, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).fontWeight(.medium)
                if !entry.text.isEmpty { Text(entry.text).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func button(_ link: HelpTopic.Link) -> some View {
        switch link {
        case .screenRecording: Button("Bildschirmaufnahme erlauben …") { NSWorkspace.shared.open(ScreenCapture.settingsURL) }
        case .issues: Button("Fehler melden …") { NSWorkspace.shared.open(URL(string: "https://github.com/jakobeichberger/Blitzbild/issues")!) }
        }
    }
}
