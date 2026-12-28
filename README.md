# Blitzbild

Native Screenshot-App für die macOS-Menüleiste, nach dem Vorbild von Lightshot. Swift/AppKit, nur Apple Silicon, ab macOS 15, ohne Fremdbibliotheken.

## Bedienung

Klick auf das Symbol in der Menüleiste oder **⇧⌘2** startet die Auswahl. Rechtsklick öffnet das Menü mit Texterkennung, Video, Verlauf, Tastenkürzel, Ton, Speicherort und Autostart.

| Eingabe | Wirkung |
| --- | --- |
| Ziehen | Bereich auswählen, danach verschieben oder an den Griffen anpassen |
| Klick | Fenster unter der Maus auswählen |
| ⌥ + Ziehen | Bereich beim Loslassen sofort kopieren |
| ⌘C oder Eingabe | Kopieren |
| ⌘S | Als PNG speichern (Standard: `~/Pictures/Blitzbild`) |
| ⌘P | Anpinnen (ziehen, Mausrad für Größe, Doppelklick schließt) |
| Klick auf markierte Zeile | Nur diese Textzeile kopieren (Markierung im Menü abschaltbar) |
| ⌘T | Text kopieren (wird schon während der Auswahl im Hintergrund erkannt) |
| ⌘E | An die Claude-App senden |
| ⌘G | Bildersuche mit Google (dort mit ⌘V einfügen) |
| ⌘R | Bereich als Video aufnehmen; Klick auf das Symbol oder das Tastenkürzel beendet |
| ⌘A | Ganzer Bildschirm |
| ⌘Z / ⇧⌘Z | Rückgängig / Wiederholen |
| Pfeiltasten, mit ⇧ | Auswahl verschieben, Größe ändern |
| Mausrad | Strichstärke bzw. Schriftgröße |
| ⇧ beim Zeichnen | Quadrat bzw. 45°-Schritte |
| Esc | Werkzeug weglegen, dann abbrechen |

## Datenschutz

Texterkennung und Verlauf bleiben auf dem Mac; der Verlauf (10 Bilder) liegt nur im Arbeitsspeicher. Bilder verlassen den Mac nur, wenn du sie über Claude, Google oder „Teilen“ selbst weitergibst. Dateien zur Übergabe an andere Apps liegen im temporären Ordner und werden beim nächsten Start gelöscht.

## Bauen

```bash
swift test
BLITZBILD_LIVE=1 swift test --filter LiveTests   # nimmt wirklich auf
./build.sh install
```

Die App braucht die Berechtigung „Bildschirmaufnahme“. `build.sh` signiert mit dem lokalen Zertifikat „Blitzbild Lokale Signatur“, falls es im Schlüsselbund liegt, damit die Freigabe neue Builds übersteht. Sonst wird ad hoc signiert, und macOS fragt nach jedem Build erneut. Eigenes Zertifikat: `SIGN_IDENTITY="…" ./build.sh install`.
