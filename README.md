# Blitzbild

Native Screenshot-App für die macOS-Menüleiste, nach dem Vorbild von Lightshot. Swift/AppKit, nur Apple Silicon, ab macOS 15, ohne Fremdbibliotheken.

## Bedienung

Klick auf das Symbol in der Menüleiste oder **⇧⌘2** startet die Auswahl. **⌥⇧⌘2** kopiert den letzten Bereich noch einmal. Rechtsklick öffnet das Menü mit Verzögerung (3, 5, 10 s), Scrollaufnahme, Texterkennung, Übersetzung, Video, Verlauf und Einstellungen.

| Eingabe | Wirkung |
| --- | --- |
| Ziehen | Bereich auswählen, danach verschieben oder an den Griffen anpassen |
| Klick | Fenster unter der Maus auswählen |
| ⌥ + Ziehen | Bereich beim Loslassen sofort kopieren |
| ⌘C oder Eingabe | Kopieren |
| ⌘S | Als PNG speichern (Standard: `~/Pictures/Blitzbild`) |
| ⌘P | Anpinnen (ziehen, Mausrad für Größe, Doppelklick schließt) |
| Klick auf markierte Zeile | Nur diese Textzeile kopieren (Markierung im Menü abschaltbar) |
| Klick auf Code (grün) oder Zeile mit Link | Inhalt anzeigen, dann öffnen oder kopieren |
| Klick auf Zeichnung (ohne Werkzeug) | Auswählen: ziehen oder Pfeiltasten verschieben, Farbe ändern, ⌫ löscht |
| ⌘L | Text übersetzen (Sprachpakete von macOS) |
| ⌘D | Scrollend aufnehmen: selbst langsam scrollen, dann „Fertig“ oder Klick auf das Symbol |
| ⌘T | Text kopieren (wird schon während der Auswahl im Hintergrund erkannt) |
| ⌘E | An die Claude-App senden |
| ⌘G | Bildersuche mit Google (dort mit ⌘V einfügen) |
| ⌘R | Bereich als Video aufnehmen; Klick auf das Symbol oder das Tastenkürzel beendet. Der Hinweis danach öffnet den Editor zum Kürzen und für GIFs |
| ⌘A | Ganzer Bildschirm |
| ⌘Z / ⇧⌘Z | Rückgängig / Wiederholen |
| Pfeiltasten, mit ⇧ | Auswahl verschieben, Größe ändern |
| Mausrad | Strichstärke bzw. Schriftgröße |
| ⇧ beim Zeichnen | Quadrat bzw. 45°-Schritte |
| Esc | Werkzeug weglegen bzw. Markierung aufheben, dann abbrechen |

## Datenschutz

Texterkennung, Übersetzung und Verlauf bleiben auf dem Mac. Der Verlauf (höchstens 200 Bilder und 30 Tage, samt erkanntem Text) liegt unverschlüsselt in `~/Library/Application Support/Blitzbild/Verlauf`, nur für den eigenen Benutzer lesbar. „Verlauf dauerhaft speichern“ im Menü schaltet das ab und löscht ihn; dann bleiben zehn Bilder im Arbeitsspeicher. Bilder verlassen den Mac nur, wenn du sie über Claude, Google oder „Teilen“ selbst weitergibst. Dateien zur Übergabe an andere Apps liegen im temporären Ordner und werden beim nächsten Start gelöscht.

## Bauen

```bash
swift test
BLITZBILD_LIVE=1 swift test --filter LiveTests   # nimmt wirklich auf
./build.sh install
```

Die App braucht die Berechtigung „Bildschirmaufnahme“. `build.sh` signiert mit dem lokalen Zertifikat „Blitzbild Lokale Signatur“, falls es im Schlüsselbund liegt, damit die Freigabe neue Builds übersteht. Sonst wird ad hoc signiert, und macOS fragt nach jedem Build erneut. Eigenes Zertifikat: `SIGN_IDENTITY="…" ./build.sh install`.
