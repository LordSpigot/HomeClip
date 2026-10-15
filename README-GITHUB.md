<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="branding/homeclip-logo-dark.png">
    <img src="branding/homeclip-logo-light.png" width="112" alt="HomeClip Logo">
  </picture>
</p>

# HomeClip v0.6.1 — GitHub Build (ohne lokale Flutter-Installation)

HomeClip ist eine manuell befüllte, verschlüsselte, masterlose Heimnetz-Ablage für Android, iOS und Windows 11. Die P2P-Synchronisierung bleibt aus v0.4 erhalten.

## Neu in 0.6.1 – stabile Sync-Anzeige und Windows-Freeze-Fix

- Das Synchronisieren-Symbol bleibt auf Windows und iOS an derselben Stelle und wird nicht mehr bei jedem Netzwerkereignis durch einen Spinner ersetzt.
- Nur bei länger als 350 ms anhaltendem Abgleich erscheint eine kleine **statische** Aktivitätsmarkierung; kurze automatische Syncs erzeugen kein Blinken.
- Die Geräteanzeige zeigt einen ruhigen Verbindungspunkt statt einer dauerhaft laufenden 60-fps-Pulsanimation. Keine neuen UI-Abhängigkeiten.
- Wenn noch kein Peer bekannt ist, wird kein nutzloser Sync-Statuswechsel ausgelöst.
- Der bereits bestätigte Windows-TCP-FrameReader-Hotfix wurde integriert (warten auf weitere Paketdaten statt Endlosschleife), inklusive Fragmentierungstest.
- P2P-Verschlüsselung, erprobte bidirektionale Datenübertragung, gespeicherte Direktverbindungen und Wiederverbindung bleiben unverändert.
- Vor einem Build erst `target: preflight` ausführen; hier wurde mangels Flutter-SDK kein plattformseitiger Build geprüft.

## Neu in 0.6.0 – Logo, Dark Mode & modernere Oberfläche

**Branding**
- Eigenes HomeClip-Logo (Haus + Ablage-Notiz) in einer hellen und einer **Dark-Mode-Variante**. In der App wechselt das Logo automatisch mit dem Design (als Flutter-`CustomPainter`, gestochen scharf, ohne Bild-Assets oder neues Plugin).
- Echte App-Icons statt Flutter-Standardicon:
  - **Android:** adaptives Icon + **Themed/Monochrome-Icon** (Android 13+), Splash in Hell/Dunkel (inkl. Android 12+ Splash-API).
  - **iOS:** Icon mit **Light-, Dark- und Tinted-Variante** (iOS 18+), Startbildschirm folgt Hell/Dunkel.
  - **Windows:** mehrstufiges `app_icon.ico` (16–256 px, kleine Größen mit vergrößertem Zeichen), Fenstertitel „HomeClip“, sinnvolle Start- und Mindestgröße, Setup-EXE mit Icon.
- App-Name überall „HomeClip“ (vorher „homeclip“/„Homeclip“).
- Alle Assets liegen fertig unter `branding/`; `tool/patch_platforms.py` spielt sie in die von `flutter create` erzeugten Projekte ein. Neu erzeugen: `python3 tool/branding/generate_icons.py` (nur lokal nötig, Quelle der Geometrie: `tool/branding/logo.py`).

**Oberfläche**
- Das vorhandene, aber bisher ungenutzte `AppTheme` ist jetzt aktiv und auf die Logo-Farben abgestimmt; weiche Theme-Übergänge, App-Hintergrund = Splash-Farbe (kein Farbblitz beim Start).
- Startseite: mattierte App-Bar mit Logo, Live-Geräteanzeige (pulsierend, antippen → Geräteliste), Sync-Status, **Suche**, **Filter-Chips** (Texte/Bilder/Videos/Dateien mit Anzahl), Gruppierung nach *Heute / Gestern / Diese Woche …*.
- **Wischen zum Löschen mit „Rückgängig“** (auch über das Menü).
- Neue Karten: farbige Typ-Kacheln, Link-Erkennung, Herkunftsgerät, Kopier-Symbol wird kurz zum Häkchen, Wolken-Badge für noch nicht geladene Dateien.
- **Vollbild-Bildbetrachter** mit Zoom (Pinch, Doppeltippen, Mausrad) und Teilen/Speichern/In-Fotos direkt dort; Detail-Sheet für Videos/Dateien.
- Neues „Hinzufügen“-Sheet mit vier Kacheln, Text-Eingabe als Bottom Sheet.
- Einrichtung, Einstellungen (mit Hell/Dunkel-Vorschau beider Logos) und Netzwerkdiagnose im neuen Glas-Design.
- **Windows:** Tastenkürzel `Strg+V` (Zwischenablage hinzufügen, weiterhin mit Vorschau), `Strg+N`, `Strg+F`, `F5`, `Esc`, Rechtsklick-Menü auf Einträgen, `Strg+Enter` zum Absenden.
- iPad: Teilen-Popover bekommt eine Position (verhindert Absturz/Fehler beim Teilen).
- Netzwerkarchitektur unverändert; einzig der Sync-Status wird jetzt an die UI gemeldet.

## Neu in 0.5.0

- Kompaktere Einträge und Liquid-Glass-inspirierte, adaptive Flutter-Oberfläche, ohne zusätzliche UI-Plugins.
- Beim Antippen von **Hinzufügen** wird ausschließlich auf diese Benutzeraktion hin der Text der System-Zwischenablage gelesen. Bei vorhandenem Text: erst Vorschau und **Ja, zur Ablage hinzufügen**. Keine automatische Zwischenablage-Überwachung. Für Bilder/Videos/Dateien weiterhin manuelle Dateiauswahl.
- Text: ausschließlich Kopier-Symbol. Antippen des Eintrags öffnet den vollständigen Text.
- Dateien: Speicher-Icon für **Speichern unter**, dazu Teilen, Löschen, und auf iPhone/Android für Medien **In Fotos sichern** im Drei-Punkte-Menü. Noch nicht lokal vorhandene Medien müssen zuerst geladen werden.
- Ein einziges neues Plugin `file_saver: 0.7.0`: native Speichern-unter-Auswahl plus iOS/Android-Fotomediathek. Medien werden aus einem Dateipfad kopiert, nicht vollständig in Dart geladen.
- iOS `NSPhotoLibraryAddUsageDescription` und `UIFileSharingEnabled` werden vom bestehenden Plist-Patcher ergänzt.
- Windows: ZIP weiterhin vorhanden, optionaler **HomeClip-Windows-Setup-v0.6.1.exe** (Inno Setup, Startmenü-Eintrag, Deinstallation). Das ist eine normale installierbare Windows-Desktop-App, **kein Microsoft-Store-/MSIX-Paket**.

## GitHub verwenden

1. Den *Inhalt* von `HomeClip/` in die Repository-Wurzel hochladen/ersetzen. Die alte `tool/patch_platforms.py` ersetzen und den neuen Ordner `branding/` mit hochladen.
2. GitHub → Actions → Build HomeClip → **Run workflow** → **target: preflight**. Erst warten, bis `flutter pub get`, `flutter analyze`, `flutter build bundle --release`, `flutter test`, Versions-/Branding-Prüfung und Plattform-Patch-Prüfung grün sind.
3. Anschließend **target: android**, **windows**, **ios** oder **all** wählen. `all` führt die Jobs nacheinander aus (Android → Windows → iOS), um bezahlte macOS-Minuten erst am Ende auszugeben.
4. Unter **Artifacts** die entsprechenden Ausgaben herunterladen.

## Installieren

- Android: APK installieren.
- Windows: `HomeClip-Windows-v0.6.1-x64.zip` entpacken oder die Setup-EXE verwenden (falls sie erfolgreich erzeugt wurde). Der Windows-Installer ist nicht digital signiert und kann deshalb SmartScreen-Warnungen auslösen.
- iOS: Ausgabe `HomeClip-iOS-v0.6.1-unsigned.ipa`. Die unsigned IPA ist **nicht direkt installierbar**; ein iPhone benötigt eine gültige Signatur vor der Installation.
- Beim ersten Speichern in Fotos fragt iOS die erforderliche Fotomediathek-Berechtigung an. **Speichern unter** öffnet den iOS-Dokumentenpicker.

## Technische Grenzen und Kosten

- Ohne native iOS-Share-Extension kann HomeClip aktuell nur **Text aus der Zwischenablage** direkt vorschlagen; Fotos/Videos aus der Zwischenablage nicht. Medien bleiben über die Dateiauswahl verfügbar.
- Die Liquid-Glass-Oberfläche ist Flutter-eigenes Glasdesign, keine 1:1-Implementierung der proprietären iOS-Systemkomponenten.
- Die P2P-Erkennung im realen LAN hängt weiterhin von den Betriebssystemfreigaben und der Netzkonfiguration ab. v0.5/v0.6 verändern die Netzwerkarchitektur nicht.
- **Keine Zusicherung eines erfolgreichen Plattformbuilds ohne CI.** Diese Projektdateien werden vor Veröffentlichung statisch kontrolliert; `preflight` ist der verbindliche Compilercheck.
- iOS benötigt einen GitHub-macOS-Runner für das Erzeugen der unsigned `.ipa`; das ist üblicherweise der teuerste Job. Für Microsoft-Store-MSIX ist weitere Signierungs-/Veröffentlichungseinrichtung nötig.

## Version erhöhen

Version an vier Stellen gleich halten (die Preflight-Stufe prüft das): `pubspec.yaml`, `lib/version.dart`, `APP_VERSION` in `.github/workflows/build.yml` und der Default in `tool/homeclip.iss`.
