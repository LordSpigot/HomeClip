# HomeClip v0.3.0 – GitHub-only Build

HomeClip ist eine private, bewusst manuell befüllte Heimnetz-Ablage für Text,
Bilder, Videos und Dateien. Es gibt keinen zentralen Server und kein automatisches
Mitlesen der System-Zwischenablage.

## Netzwerkarchitektur v0.3

- UDP **45872**: sehr kleine Discovery-Broadcasts im LAN
- TCP **45873**: verschlüsselter HomeClip-Handshake, Metadaten und Dateiübertragung
- kein Bonjour / mDNS / Bonsoir mehr
- kein Scan aller 253 Hosts im Subnetz mehr
- AES-256-GCM für HomeClip-Protokolldaten
- Geräte mit anderem HomeClip-Schlüssel werden bereits über den Room-Hash ignoriert;
  der eigentliche Handshake ist zusätzlich verschlüsselt

## GitHub Actions – Kostenbremse

Der Workflow läuft absichtlich sequenziell:

1. **Preflight auf Ubuntu** – `pub get`, `flutter analyze`, Patch-Prüfung
2. **Android** – nur wenn Preflight grün ist
3. **Windows** – nur wenn Android grün ist
4. **iOS/macOS** – erst ganz zuletzt, wenn alles davor grün ist

Flutter ist auf **3.47.7** gepinnt. Der Workflow startet ausschließlich manuell
über `Actions -> Build HomeClip -> Run workflow`. `concurrency` verhindert zwei
parallele HomeClip-Builds.

## Android

Für den privaten v0.3.0-Build wird `targetSdk` bewusst auf **36** gepinnt. Damit bleibt der normale Socket-Zugriff im Heimnetz auf Android 16/17 im Legacy-Modus, ohne schon die neue Android-17-Runtime-Berechtigung `ACCESS_LOCAL_NETWORK` einzubauen. Wenn HomeClip später in einen Store soll, wird diese Berechtigung sauber nachgerüstet.

## Windows

Das Heimnetz sollte in Windows als **Privat** eingestuft sein. HomeClip lauscht
auf TCP 45873 und nutzt UDP 45872 zur Erkennung. Bei einer Firewall-Abfrage nur
private Netzwerke erlauben.

## iOS

`NSLocalNetworkUsageDescription` wird beim Build in die App geschrieben. HomeClip
startet die Discovery erst nach dem ersten sichtbaren Flutter-Frame. Der erste
UDP-LAN-Zugriff soll dadurch im Vordergrund erfolgen.

Die erzeugte IPA ist absichtlich **unsigniert**.
