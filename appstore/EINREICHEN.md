# Blitzbild im Mac App Store

Vorbereitet sind Sandbox, Datenschutzangaben, Icon, Store-Bilder, Texte und der automatische Upload. Ein Upload wurde noch nicht erprobt, dafür fehlt das Entwicklerkonto.

## 1. Einmalig im Apple-Konto

1. Dem [Apple Developer Program](https://developer.apple.com/programs/enroll/) beitreten (99 US-Dollar im Jahr).
2. In [App Store Connect](https://appstoreconnect.apple.com) unter „Geschäftliches“ den Vertrag für kostenpflichtige Apps annehmen und Bank- und Steuerdaten eintragen. Vorher lässt sich kein Preis verkaufen.
3. Für die EU die Angaben zum Händlerstatus machen. Bei Händlern zeigt Apple Anschrift, Telefon und E-Mail öffentlich im Store.
4. Optional das [Small Business Program](https://developer.apple.com/app-store/small-business-program/) beantragen, dann behält Apple 15 statt 30 Prozent.
5. Unter [Identifiers](https://developer.apple.com/account/resources/identifiers/list) die App-ID `tech.eichberger.blitzbild` anlegen.
6. In App Store Connect eine neue App anlegen: macOS, Name „Blitzbild“, Sprache Deutsch, diese Bundle-ID, SKU `blitzbild`.

## 2. Automatischen Upload einschalten

In App Store Connect unter „Benutzer und Zugriff → Integrationen“ einen Team-Schlüssel mit der Rolle „Admin“ erstellen (nötig, damit Xcode die Zertifikate in der Cloud verwaltet) und die `.p8`-Datei laden. Dann:

```bash
gh secret set TEAM_ID --env app-store
gh secret set ASC_KEY_ID --env app-store
gh secret set ASC_ISSUER_ID --env app-store
gh secret set ASC_KEY_P8 --env app-store < AuthKey_XXXX.p8
gh variable set APPSTORE_UPLOAD --body true
```

Ab dann lädt jede neue Version auf `main` auch einen Build zu App Store Connect hoch. Die Einreichung zur Prüfung bleibt ein bewusster Klick.

Von Hand geht es mit `scripts/appstore.sh upload`; ohne `upload` wird nur gebaut und geprüft.

## 3. Angaben im Store

| Feld | Inhalt |
| --- | --- |
| Name | Blitzbild |
| Untertitel | Screenshots, Text und Video |
| Kategorie | Produktivität, zweite: Dienstprogramme |
| Preis | 0,99 € (Preise und Verfügbarkeit → Preisplan) |
| Datenschutz-URL | https://jakobeichberger.github.io/Blitzbild/datenschutz.html |
| Support-URL | https://github.com/jakobeichberger/Blitzbild/issues |
| Marketing-URL | https://jakobeichberger.github.io/Blitzbild/ |
| App-Datenschutz | Es werden keine Daten erfasst |
| Altersfreigabe | alle Fragen „Nein“ |
| Copyright | 2026 Jakob Eichberger |
| Bilder | `docs/images/markieren.png` und `docs/images/texterkennung.png` (2880 × 1800) |

**Werbetext**

> Bereich aufziehen, markieren, fertig. Text steht schon bereit, bevor du ihn brauchst.

**Schlüsselwörter**

```
Bildschirmfoto,OCR,Texterkennung,Bildschirmaufnahme,GIF,Pfeil,verpixeln,QR,übersetzen,Menüleiste
```

**Beschreibung**

> Blitzbild macht Screenshots so schnell, wie du sie brauchst. Ein Klick in der Menüleiste oder ein Tastenkürzel, Bereich aufziehen, kopieren.
>
> AUFNEHMEN
> • Bereich, Fenster oder ganzer Bildschirm
> • Mit Verzögerung oder scrollend für lange Seiten
> • Letzten Bereich mit einem Kürzel wiederholen
>
> MARKIEREN
> • Stift, Pfeil, Rechteck, Textmarker, Text und nummerierte Schritte
> • Vertrauliches verpixeln
> • Jede Zeichnung nachträglich verschieben, umfärben oder löschen
>
> TEXT ERKENNEN
> • Text und QR-Codes werden schon während der Auswahl gelesen
> • Einzelne Zeilen per Klick kopieren, Links direkt öffnen
> • Übersetzen mit den Sprachpaketen von macOS
>
> VIDEO
> • Bereich mit Ton und Mausklicks aufnehmen
> • Kürzen und als GIF sichern
>
> PRIVAT
> Texterkennung, Übersetzung und Verlauf bleiben auf deinem Mac. Kein Konto, keine Werbung, keine Datensammlung.
>
> Für Macs mit Apple Silicon ab macOS 15.

**Hinweise für die Prüfung** (Englisch, für Apple)

> Blitzbild lives in the menu bar and the Dock. After launch, click the viewfinder icon in the menu bar, click the Dock icon or press Shift-Command-2. macOS asks for Screen Recording permission; please allow it and relaunch the app. Then drag to select an area and press Command-C to copy. Right-click the icon for all other features. Screen Recording is used only to take screenshots and videos the user starts. The microphone is used only for videos and only after the user turns it on in the menu. No account is needed, and the app collects no data.

## 4. Vor dem Einreichen

- Die Store-Version einmal über TestFlight installieren und Aufnahme, Video, Speicherort und Autostart ausprobieren.
- Die kostenlosen Downloads auf GitHub bleiben neben der Store-Version bestehen (entschieden am 29.12.2026).
- Die App nutzt die Namen „Claude“ und „Google“ für zwei Knöpfe. Beanstandet Apple das, helfen neutrale Bezeichnungen.
