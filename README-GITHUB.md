# HomeClip v0.2.1 — GitHub-only Build + Netzwerkdiagnose

Du brauchst lokal weder Flutter, Android Studio noch einen Mac. Die CI erzeugt die nativen Projekte und baut Android, Windows und **iOS unsigniert**.

## Upgrade

1. Bestehendes privates GitHub-Repository `HomeClip` öffnen.
2. Die Inhalte dieses `HomeClip`-Ordners in die Repo-Root übernehmen (mit gleicher Verzeichnisstruktur). Bei bereits angepassten Dateien Änderungen vergleichen, nicht blind überschreiben.
3. **Neuen Commit** erstellen.
4. `Actions → Build HomeClip → Run workflow` auf `main` starten (nicht alten Run erneut starten).
5. Unter `Artifacts` die neuen Builds herunterladen und auf beiden Geräten aktualisieren.

## Neu in 0.2.1

- iOS: Flutter 3.41+ `UIScene`-Lifecycle und `FlutterImplicitEngineDelegate`; MethodChannel wird nicht mehr über das beim Start möglicherweise fehlende `window.rootViewController` registriert.
- iOS: native Bonjour-Anforderung und lesbarer Status (`bereit`, `wartet`, `fehlgeschlagen`, `Channel fehlt`).
- iOS CI: prüft die **gebauten** `Info.plist`-Einträge und `UIScene`-Konfiguration.
- Alle Geräte: `Einstellungen → Netzwerkdiagnose & direkte Verbindung` zeigt IP-Adresse und TCP-Port.
- Alle Geräte: direkter, verschlüsselter HomeClip-Handshake über private IPv4 + Port (`192.168.178.20:45873`) als Bonjour-Fallback.
- Direktverbindungen werden lokal gespeichert und erneut versucht, sobald das Ziel erreichbar ist.
- Bonjour-Fehler und Ereigniszähler statt stillschweigend `0 Geräte`.
- Nur **manuell hinzugefügte** Texte und Dateien werden synchronisiert; keine Clipboard-Überwachung.

## Praktischer Test

1. iOS- und Windows-App im Vordergrund öffnen.
2. Auf **beiden** `Einstellungen → Netzwerkdiagnose` öffnen.
3. Auf iOS `LAN-Berechtigung prüfen & Suche neu starten` drücken und die iOS-Abfrage erlauben.
4. Auf Windows die in `Eigene LAN-Adressen` angezeigte Adresse (z. B. `192.168.178.20:45873`) kopieren und auf dem iPhone bei `Direktverbindung` eintragen.
5. `Direkt verbinden` drücken. Bei Erfolg sollte `1 Gerät online` und ein normaler HomeClip-Sync erscheinen.
6. Falls Windows die iPhone-App finden soll, dieselbe Verbindung in Gegenrichtung mit der iPhone-LAN-Adresse durchführen.

## Fehlerauswertung

- `iOS-Channel nicht registriert`: falsches/älteres Build installiert, oder neue `UIScene`-AppDelegate-Registrierung wurde nicht mitgebaut.
- `Bonjour wartet` mit PolicyDenied oder NoAuth: Local-Network-Berechtigung fehlt/ist blockiert.
- `TCP ... nicht erreichbar`: falsche IP, Firewall auf Windows, Gast-WLAN/AP-Isolation, VPN oder Client gerade nicht aktiv.
- `Handshake ... fehlgeschlagen`: Apps erreichen sich möglicherweise, aber Netzwerkschlüssel stimmen nicht überein oder Protokollversionen unterscheiden sich.
- Ein direkter TCP-Peer benötigt den **aktuellen** Port. HomeClip bevorzugt `45873`, fällt bei belegtem Port jedoch auf einen freien Port zurück.

## Sicherheit

HomeClip erlaubt direkte Verbindungen nur zu privaten IPv4-Adressen. Jede HomeClip-Nachricht einschließlich `hello` wird mit dem gemeinsamen Netzwerkschlüssel AES-256-GCM-verschlüsselt. Die Adressen werden nur auf dem jeweiligen Gerät gespeichert. Kein zentraler Server. Öffne den HomeClip-TCP-Port nur im **privaten** Heimnetz, nicht ins Internet.

## iOS Installation

Die GitHub-Action erzeugt eine **unsignierte** IPA. Auf einem unveränderten iPhone ist eine gültige Signierung durch den verwendeten Sideload-/Installationsweg nötig; eine unsignierte IPA ist nicht unmittelbar installierbar. Beim Installieren die neue App-Version und identische Bundle-ID sicherstellen.

## Hinweis zu Tests

Quelltext und Python-Patcher wurden statisch geprüft. Flutter, Xcode und ein realer Windows/iOS-Netzwerk-Test standen bei Erstellung nicht zur Verfügung; erfolgreiche Builds und automatische Discovery sind noch nicht verifiziert.
