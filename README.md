# Blitzbild

Native Screenshot-App für die macOS-Menüleiste, nach dem Vorbild von Lightshot. Swift/AppKit, nur Apple Silicon, ab macOS 14, ohne Fremdbibliotheken. Es wird nichts hochgeladen.

## Bedienung

Klick auf das Symbol in der Menüleiste oder **⇧⌘2** startet die Auswahl. Rechtsklick auf das Symbol öffnet das Menü (Tastenkürzel, Speicherort, Autostart).

| Eingabe | Wirkung |
| --- | --- |
| Ziehen | Bereich auswählen, danach verschieben oder an den Griffen anpassen |
| ⌥ + Ziehen | Bereich beim Loslassen sofort kopieren |
| ⌘C oder Eingabe | Kopieren |
| ⌘S | Als PNG speichern (Standard: `~/Pictures/Blitzbild`) |
| ⌘A | Ganzer Bildschirm |
| ⌘Z / ⇧⌘Z | Rückgängig / Wiederholen |
| Pfeiltasten, mit ⇧ | Auswahl verschieben, Größe ändern |
| Mausrad | Strichstärke bzw. Schriftgröße |
| ⇧ beim Zeichnen | Quadrat bzw. 45°-Schritte |
| Esc | Abbrechen |

## Bauen

```bash
swift test
./build.sh install
```

macOS verlangt die Berechtigung „Bildschirmaufnahme“. Ohne Entwicklerzertifikat wird die App ad hoc signiert; macOS fragt dann nach jedem neuen Build erneut. Mit `SIGN_IDENTITY="…" ./build.sh install` lässt sich ein eigenes Zertifikat verwenden.
