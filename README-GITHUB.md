# HomeClip v0.5.0 — GitHub Build (ohne lokale Flutter-Installation)

HomeClip ist eine manuell befüllte, verschlüsselte, masterlose Heimnetz-Ablage für Android, iOS und Windows 11. Die P2P-Synchronisierung bleibt aus v0.4 erhalten.

## Neu in 0.5.0

- Kompaktere Einträge und Liquid-Glass-inspirierte, adaptive Flutter-Oberfläche, ohne zusätzliche UI-Plugins.
- Beim Antippen von **Hinzufügen** wird ausschließlich auf diese Benutzeraktion hin der Text der System-Zwischenablage gelesen. Bei vorhandenem Text: erst Vorschau und **Ja, zur Ablage hinzufügen**. Keine automatische Zwischenablage-Überwachung. Für Bilder/Videos/Dateien weiterhin manuelle Dateiauswahl.
- Text: ausschließlich Kopier-Symbol. Antippen des Eintrags öffnet den vollständigen Text.
- Dateien: Speicher-Icon für **Speichern unter**, dazu Teilen, Löschen, und auf iPhone/Android für Medien **In Fotos sichern** im Drei-Punkte-Menü. Noch nicht lokal vorhandene Medien müssen zuerst geladen werden.
- Ein einziges neues Plugin `file_saver: 0.7.0`: native Speichern-unter-Auswahl plus iOS/Android-Fotomediathek. Medien werden aus einem Dateipfad kopiert, nicht vollständig in Dart geladen.
- iOS `NSPhotoLibraryAddUsageDescription` und `UIFileSharingEnabled` werden vom bestehenden Plist-Patcher ergänzt.
- Windows: ZIP weiterhin vorhanden, optionaler **HomeClip-Windows-Setup-v0.5.0.exe** (Inno Setup, Startmenü-Eintrag, Deinstallation). Das ist eine normale installierbare Windows-Desktop-App, **kein Microsoft-Store-/MSIX-Paket**.

## GitHub verwenden

1. Den *Inhalt* von `HomeClip/` in die Repository-Wurzel hochladen/ersetzen. Die alte `tool/patch_platforms.py` ersetzen.
2. GitHub → Actions → Build HomeClip → **Run workflow** → **target: preflight**. Erst warten, bis `flutter pub get`, `flutter analyze`, `flutter build bundle --release`, `flutter test` und Plattform-Patch-Prüfung grün sind.
3. Anschließend **target: android**, **windows**, **ios** oder **all** wählen. `all` führt die Jobs nacheinander aus (Android → Windows → iOS), um bezahlte macOS-Minuten erst am Ende auszugeben.
4. Unter **Artifacts** die entsprechenden Ausgaben herunterladen.

## Installieren

- Android: APK installieren.
- Windows: `HomeClip-Windows-v0.5.0-x64.zip` entpacken oder die Setup-EXE verwenden (falls sie erfolgreich erzeugt wurde). Der Windows-Installer ist nicht digital signiert und kann deshalb SmartScreen-Warnungen auslösen.
- iOS: Ausgabe `HomeClip-iOS-v0.5.0-unsigned.ipa`. Die unsigned IPA ist **nicht direkt installierbar**; ein iPhone benötigt eine gültige Signatur vor der Installation.
- Beim ersten Speichern in Fotos fragt iOS die erforderliche Fotomediathek-Berechtigung an. **Speichern unter** öffnet den iOS-Dokumentenpicker.

## Technische Grenzen und Kosten

- Ohne native iOS-Share-Extension kann HomeClip aktuell nur **Text aus der Zwischenablage** direkt vorschlagen; Fotos/Videos aus der Zwischenablage nicht. Medien bleiben über die Dateiauswahl verfügbar.
- Die Liquid-Glass-Oberfläche ist Flutter-eigenes Glasdesign, keine 1:1-Implementierung der proprietären iOS-Systemkomponenten.
- Die P2P-Erkennung im realen LAN hängt weiterhin von den Betriebssystemfreigaben und der Netzkonfiguration ab. v0.5.0 verändert die Netzwerkarchitektur nicht.
- **Keine Zusicherung eines erfolgreichen Plattformbuilds ohne CI.** Diese Projektdateien werden vor Veröffentlichung statisch kontrolliert; `preflight` ist der verbindliche Compilercheck.
- iOS benötigt einen GitHub-macOS-Runner für das Erzeugen der unsigned `.ipa`; das ist üblicherweise der teuerste Job. Für Microsoft-Store-MSIX ist weitere Signierungs-/Veröffentlichungseinrichtung nötig.
