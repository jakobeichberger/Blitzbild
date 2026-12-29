<div align="center">

<img src="docs/images/icon.png" width="128" alt="Icon von Blitzbild">

# Blitzbild

**Screenshots direkt aus der Mac-Menüleiste: aufnehmen, markieren, Text erkennen, teilen.**

[![Tests](https://github.com/jakobeichberger/Blitzbild/actions/workflows/ci.yml/badge.svg)](https://github.com/jakobeichberger/Blitzbild/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/jakobeichberger/Blitzbild)](https://github.com/jakobeichberger/Blitzbild/releases/latest)
![macOS 15+](https://img.shields.io/badge/macOS-15%2B-blue)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-nativ-blue)

[Herunterladen](https://github.com/jakobeichberger/Blitzbild/releases/latest) · [Bedienung](#bedienung) · [Datenschutz](https://jakobeichberger.github.io/Blitzbild/datenschutz.html) · [Änderungen](CHANGELOG.md)

</div>

![Auswahl mit Rechteck, Pfeil, Nummer und verpixeltem Kennwort](docs/images/markieren.png)

*Blitzbild is a native screenshot tool for the macOS menu bar with annotations, on-device OCR, translation and video. The app is in German.*

## Funktionen

- **Aufnehmen:** Bereich, Fenster oder ganzer Bildschirm, auch verzögert oder scrollend
- **Markieren:** Stift, Linie, Pfeil, Rechteck, Textmarker, Text, Nummern und Verpixeln, alles nachträglich änderbar
- **Text erkennen:** läuft schon während der Auswahl; Zeilen, Links und QR-Codes sind anklickbar
- **Übersetzen:** mit den Sprachpaketen von macOS
- **Video:** mit Ton und Mausklicks, danach kürzen oder als GIF sichern
- **Weiterverwenden:** anpinnen, Verlauf durchsuchen, teilen, an Claude senden, Bildersuche

![Erkannte Textzeilen sind hervorgehoben und anklickbar](docs/images/texterkennung.png)

## Installation

Nötig sind ein Mac mit Apple Silicon und macOS 15 oder neuer.

1. `Blitzbild-….zip` vom [neuesten Release](https://github.com/jakobeichberger/Blitzbild/releases/latest) laden, entpacken und die App in den Ordner „Programme“ ziehen.
2. Blitzbild öffnen. Die Downloads sind nicht von Apple beglaubigt, deshalb blockiert macOS den ersten Start. Erlaube ihn unter „Systemeinstellungen → Datenschutz & Sicherheit → Dennoch öffnen“.
3. Beim ersten Screenshot die Bildschirmaufnahme erlauben und Blitzbild neu starten. Nach einem Update fragt macOS erneut.

## Bedienung

Klick auf das Symbol in der Menüleiste oder im Dock oder **⇧⌘2** startet die Auswahl. **⌥⇧⌘2** kopiert den letzten Bereich noch einmal. Ein Rechtsklick öffnet das Menü mit Verzögerung, Verlauf, Einstellungen und der durchsuchbaren Hilfe.

| Eingabe | Wirkung |
| --- | --- |
| Ziehen | Bereich auswählen, danach verschieben oder an den Griffen anpassen |
| Klick | Fenster unter der Maus auswählen |
| ⌘A | Ganzer Bildschirm |
| ⌘C oder Eingabe | Kopieren |
| ⌘S | Als PNG speichern (Standard: `~/Pictures/Blitzbild`) |
| ⌘T | Erkannten Text kopieren |
| ⌘L | Text übersetzen |
| ⌘R | Bereich als Video aufnehmen, Klick auf das Symbol beendet |
| Esc | Werkzeug weglegen, dann abbrechen |

<details>
<summary>Alle weiteren Eingaben</summary>

| Eingabe | Wirkung |
| --- | --- |
| ⌥ + Ziehen | Bereich beim Loslassen sofort kopieren |
| ⌘P | Anpinnen (ziehen, Mausrad für Größe, Doppelklick schließt) |
| ⌘D | Scrollend aufnehmen: selbst langsam scrollen, dann „Fertig“ oder Klick auf das Symbol |
| ⌘E | An die Claude-App senden |
| ⌘G | Bildersuche mit Google (dort mit ⌘V einfügen) |
| Klick auf markierte Zeile | Nur diese Textzeile kopieren (Markierung im Menü abschaltbar) |
| Klick auf Code (grün) oder Zeile mit Link | Inhalt anzeigen, dann öffnen oder kopieren |
| Klick auf Zeichnung (ohne Werkzeug) | Auswählen: verschieben, Farbe ändern, ⌫ löscht |
| ⌘Z / ⇧⌘Z | Rückgängig / Wiederholen |
| Pfeiltasten, mit ⇧ | Auswahl verschieben, Größe ändern |
| Mausrad | Strichstärke oder Schriftgröße |
| ⇧ beim Zeichnen | Quadrat oder 45°-Schritte |

</details>

## Datenschutz

Texterkennung, Übersetzung und Verlauf bleiben auf dem Mac, Blitzbild sammelt keine Daten. Der Verlauf (höchstens 200 Bilder und 30 Tage) liegt unverschlüsselt in `~/Library/Application Support/Blitzbild/Verlauf` und lässt sich im Menü abschalten. Bilder verlassen den Mac nur, wenn du sie selbst weitergibst. Mehr in der [Datenschutzerklärung](https://jakobeichberger.github.io/Blitzbild/datenschutz.html).

## Selbst bauen

```bash
git clone https://github.com/jakobeichberger/Blitzbild.git
cd Blitzbild
./build.sh install
```

Tests, Signatur und Releases beschreibt [CONTRIBUTING.md](CONTRIBUTING.md).

## Lizenz

Der Code ist einsehbar, aber nicht Open Source. Alle Rechte vorbehalten, Details in [LICENSE](LICENSE).
