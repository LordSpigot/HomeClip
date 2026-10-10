# HomeClip v0.4.0 – masterless P2P

HomeClip ist eine private, bewusst manuell befüllte Heimnetz-Ablage für Text,
Bilder, Videos und Dateien. Es gibt **keinen zentralen Server**, keinen Master und
kein automatisches Mitschneiden der System-Zwischenablage.

## Masterless-Synchronisierung

Jedes Gerät ist gleichberechtigt und hält einen eigenen lokalen Stand.
Bei einer Verbindung tauschen beide Peers ihre Metadaten aus und mergen sie.

- neue Einträge bekommen eine UUID + Hybrid Logical Clock (HLC)
- die logisch neuere Revision gewinnt – nicht Windows, iPhone oder Android
- Löschungen werden als **Tombstones** weitergegeben
- ein später wieder online kommendes Gerät kann gelöschte Einträge daher nicht
  versehentlich wiederherstellen
- große Dateien bleiben dezentral; jeder Peer mit lokaler Kopie kann Quelle sein
- Metadaten werden auf allen Peers gemerged, Payloads nur nach Größenregel oder
  manuell mit **Laden** übertragen

## Geräteerkennung v0.4

HomeClip verwendet keine selbstgebauten UDP-Broadcasts und keinen Subnetz-Scan.
Die Erkennung läuft über die nativen DNS-SD/Bonjour/NSD-Schnittstellen des
Betriebssystems mit dem Diensttyp:

`_homeclip._tcp`

Danach läuft der verschlüsselte HomeClip-Handshake und Sync über TCP **45873**.
Eine direkte Verbindung per `192.168.x.x:45873` bleibt als Fallback verfügbar.

## GitHub Actions – Kostenbremse

Der Workflow startet ausschließlich manuell. Beim Klick auf **Run workflow** gibt
es die Auswahl:

- `preflight` – Standard und günstig; baut noch keine App
- `android`
- `windows`
- `ios`
- `all`

Empfohlen:

1. zuerst **preflight** ausführen
2. nur wenn dieser grün ist, **all** oder die gewünschte Plattform starten

Bei `all` läuft die Kette absichtlich sequenziell:

1. Preflight / Ubuntu: `pub get`, `flutter analyze`, `flutter test` (inkl. verschlüsseltem TCP-Loopback), Patch-Prüfung
2. Android – nur wenn Preflight grün ist
3. Windows – nur wenn Android grün ist
4. iOS/macOS – erst ganz zuletzt, wenn Windows ebenfalls grün ist

Flutter ist auf **3.47.7** gepinnt und alle direkten Dart-Abhängigkeiten sind
exakt festgelegt. Der Preflight erzeugt `pubspec.lock`; die Plattformjobs nutzen
dieselbe Lock-Datei.

## Android

Der private Build bleibt auf `targetSdk 36`. Für DNS-SD werden die nativen
Android-NSD-Berechtigungen inklusive `CHANGE_WIFI_MULTICAST_STATE` gesetzt.

## Windows 11

Das Heim-WLAN sollte als **Privat** eingestuft sein. HomeClip lauscht auf TCP
45873. Bei einer Firewall-Abfrage HomeClip für private Netzwerke zulassen.
DNS-SD verwendet die native Windows-Unterstützung des `nsd`-Plugins.

## iPhone / iPad

Der Build schreibt automatisch:

- `NSLocalNetworkUsageDescription`
- `NSBonjourServices` mit `_homeclip._tcp`

in `Info.plist`. Die Discovery startet erst nach dem ersten sichtbaren App-Frame.
Die erzeugte IPA ist weiterhin absichtlich **unsigniert**.

## Update von v0.3

Die lokale Datenbank wird beim Lesen migriert: ältere Einträge ohne HLC-Felder
bekommen deterministische Legacy-HLC-Werte aus ihrem bisherigen Zeitstempel.
Bestehende Inhalte müssen daher nicht gelöscht werden.
