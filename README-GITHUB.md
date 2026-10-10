# HomeClip v0.5.0 – masterless P2P

HomeClip ist eine private, bewusst manuell befüllte Heimnetz-Ablage für Text,
Bilder, Videos und Dateien. Es gibt **keinen zentralen Server**, keinen Master und
kein automatisches Mitschneiden der System-Zwischenablage.

## Neu in 0.5.0

**Netzwerk (Protokoll v5 – nicht kompatibel zu 0.4.x, alle Geräte aktualisieren):**

- IP-Adressen stehen im DNS-SD-TXT-Eintrag; verbunden wird per IP statt über
  `.local`-Namen (Android löst diese nicht zuverlässig auf). Adressen im selben
  Subnetz werden bevorzugt, Hyper-V/WSL/VPN-Adapter zuletzt angeboten.
- Gefundene Geräte, Direktziele und ein fehlgeschlagener DNS-SD-Start werden
  automatisch mit Backoff erneut versucht (15 s … 5 min).
- Abgleich pro Verbindung: Prüfsumme über alle `id → Revision`; nur bei
  Unterschieden werden genau die fehlenden/neueren Einträge übertragen – in
  beide Richtungen in einer Sitzung. Kein Sync-Pingpong mehr, keine 2-MB-Grenze.
- Änderungen werden sofort an alle erreichbaren Geräte geschickt und von dort
  weitergereicht, bis alle denselben Stand haben.
- Dateien laufen in einer eigenen Warteschlange mit Fortschritt; Chunks werden
  binär verschlüsselt (vorher doppelt base64). Größenprüfung nach Download.
- iOS: TCP-Server und Bonjour werden nach längerem Hintergrund neu gestartet.
- Klare Fehlermeldungen: falscher Schlüssel, veraltete Version, Firewall nur in
  eine Richtung, iOS-Freigabe „Lokales Netzwerk“.

**Design:** echtes OLED-Schwarz im Dunkelmodus (automatisch nach System),
Karten mit farbiger Kante je Inhaltsart, neue Netzwerk-Übersicht mit
Geräteliste, Status-Anzeige in der Titelleiste.

Lokale Daten bleiben erhalten (in-place Update, gleiches Speicherformat).

## Masterless-Synchronisierung

- neue Einträge bekommen eine UUID + Hybrid Logical Clock (HLC)
- die logisch neuere Revision gewinnt – nicht Windows, iPhone oder Android
- Löschungen werden als **Tombstones** weitergegeben
- große Dateien bleiben dezentral; jeder Peer mit lokaler Kopie kann Quelle sein
- Metadaten werden auf allen Peers gemerged, Payloads nur nach Größenregel oder
  manuell mit **Laden** übertragen

## Geräteerkennung

DNS-SD/Bonjour/NSD des Betriebssystems, Diensttyp `_homeclip._tcp`, danach
verschlüsselter Sync über TCP **45873** (AES-256-GCM, Schlüssel aus dem
gemeinsamen Netzwerkschlüssel). Kein UDP-Broadcast, kein Subnetz-Scan.
Direktverbindung per `192.168.x.x:45873` bleibt als Fallback und wird gemerkt.

## GitHub Actions – Kostenbremse

Der Workflow startet ausschließlich manuell (**Run workflow**):

- `preflight` – Standard und günstig; `pub get`, `flutter analyze`,
  `flutter test` (inkl. TCP-Loopback-Sync zweier Peers), Patch-Prüfung
- `android`, `windows`, `ios` – einzelne Plattform
- `all` – sequenziell: Preflight → Android → Windows → iOS

Empfohlen: zuerst **preflight**, nur wenn grün **all**.

Flutter ist auf **3.47.7** gepinnt, alle direkten Abhängigkeiten exakt
festgelegt; die Plattformjobs nutzen die `pubspec.lock` aus dem Preflight.

## Android

`targetSdk 36`; native NSD-Berechtigungen inkl. `CHANGE_WIFI_MULTICAST_STATE`.

## Windows 11

WLAN als **Privat** einstufen. HomeClip lauscht auf TCP 45873; bei der
Firewall-Abfrage für private Netzwerke zulassen. Die Netzwerk-Seite zeigt an,
wenn ein Gerät nur in eine Richtung erreichbar ist.

## iPhone / iPad

Der Build schreibt `NSLocalNetworkUsageDescription` und `NSBonjourServices`
(`_homeclip._tcp`) in die `Info.plist`. Die Discovery startet erst nach dem
ersten sichtbaren Frame. Die IPA ist absichtlich **unsigniert**.
