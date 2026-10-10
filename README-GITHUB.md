# HomeClip v0.2.2 – GitHub-only Build

HomeClip ist eine private P2P-Ablage für Text, Bilder, Videos und Dateien im Heimnetz.
Es wird nur synchronisiert, was du bewusst in HomeClip hinzufügst.

## v0.2.2 Netzwerk-Fix

- P2P startet auf iOS erst nach dem ersten sichtbaren Flutter-Frame.
- Bonjour/mDNS bleibt aktiv, ist aber nicht mehr die einzige Discovery-Methode.
- Zusätzlicher direkter TCP-LAN-Scan auf Port 45873 ohne Multicast/Broadcast.
- Der LAN-Scan läuft asynchron und mit kurzen Timeouts.
- Die Windows-Netzwerkdiagnose startet Bonjour nicht mehr komplett neu und kann dadurch nicht mehr auf einem hängenden Bonjour-Stop warten.
- Fester HomeClip-Port 45873 für zuverlässige direkte Discovery.
- iOS behält `NSLocalNetworkUsageDescription` und `_homeclip._tcp` in `NSBonjourServices`, nutzt aber keinen benutzerdefinierten AppDelegate/MethodChannel mehr.

## Lokal muss nichts installiert werden

Du brauchst lokal weder Flutter noch Android Studio noch Xcode.

Repo-Root:

- `.github/workflows/build.yml`
- `lib/`
- `tool/patch_platforms.py`
- `pubspec.yaml`
- `analysis_options.yaml`

## Build

1. Dateien in dein GitHub-Repository übernehmen.
2. GitHub → Actions → `Build HomeClip`.
3. `Run workflow`.
4. Artifacts herunterladen:
   - `HomeClip-Android`
   - `HomeClip-Windows`
   - `HomeClip-iOS-unsigned`

## iOS-Test

Nach der Installation HomeClip öffnen und im Vordergrund lassen. HomeClip startet den LAN-Zugriff erst nach dem ersten sichtbaren Frame. Unter `Einstellungen → Netzwerkdiagnose` gibt es zusätzlich `Lokales Netzwerk aktivieren & Geräte suchen`. Dieser Button führt normale TCP-Unicast-Verbindungen im lokalen /24-Netz aus und soll damit den iOS-Local-Network-Dialog auslösen.

## Windows-Firewall

HomeClip lauscht fest auf TCP-Port 45873. Für eingehende Verbindungen vom iPhone muss Windows HomeClip im privaten Netzwerk zulassen. Die App selbst benötigt keine Administratorrechte.
