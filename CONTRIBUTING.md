# Mitmachen

Fehler und Ideen bitte als [Issue](https://github.com/jakobeichberger/Blitzbild/issues/new/choose). Größere Änderungen am besten dort zuerst besprechen.

## Entwickeln

Nötig sind ein Mac mit Apple Silicon, macOS 15 oder neuer und Xcode 26 oder neuer.

```bash
swift test                                         # Tests
BLITZBILD_LIVE=1 swift test --filter LiveTests     # nimmt den Bildschirm wirklich auf
SCREENSHOT_DIR=docs/images swift test --filter ScreenshotTests   # Bilder für README und Store
swift scripts/icon.swift                           # App-Icon
./build.sh install                                 # bauen, nach /Applications kopieren, starten
```

`build.sh` signiert mit dem Zertifikat „Blitzbild Lokale Signatur“, falls es im Schlüsselbund liegt, damit die Freigabe der Bildschirmaufnahme neue Builds übersteht. Sonst wird ad hoc signiert, und macOS fragt nach jedem Build erneut. Eigenes Zertifikat: `SIGN_IDENTITY="…" ./build.sh install`.

Das Projekt kommt ohne Fremdbibliotheken aus, das soll so bleiben. Neue Logik bekommt einen Test.

## Veröffentlichen

1. In `Resources/Info.plist` `CFBundleShortVersionString` erhöhen, `CFBundleVersion` um 1.
2. In `CHANGELOG.md` einen Abschnitt `## [x.y.z] – Datum` ergänzen.
3. Nach `main` bringen. GitHub Actions testet, baut und veröffentlicht das Release `vx.y.z`.

Der App Store ist in [appstore/EINREICHEN.md](appstore/EINREICHEN.md) beschrieben.

## Rechte

Blitzbild steht unter keiner Open-Source-Lizenz (siehe [LICENSE](LICENSE)) und soll auch verkauft werden. Mit einem Pull Request erlaubst du, dass dein Beitrag als Teil von Blitzbild genutzt, verändert und verkauft wird.
