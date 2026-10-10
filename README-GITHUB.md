# HomeClip v0.2.0 – GitHub-only Build

Lokal brauchst du **kein Flutter, kein Android Studio und kein Xcode**.

## Neu in v0.2.0

- Gerätename wird automatisch erkannt:
  - iOS: möglichst konkretes Modell, z. B. `iPhone 17 Pro`
  - Android: Hersteller + Modell
  - Windows: `Windows-PC · RECHNERNAME`
- keine manuelle Gerätename-Eingabe im Setup mehr
- iOS fordert den Zugriff auf das lokale Netzwerk beim Start des P2P-Netzwerks explizit an
- GitHub prüft vor und nach dem iOS-Build, ob `NSLocalNetworkUsageDescription` und `_homeclip._tcp` wirklich in der App stecken
- P2P-Netzwerkstatus in den Einstellungen
- bevorzugter TCP-Port 45873 (mit automatischem Fallback)
- doppelter Datei-Download-Request im P2P-Code entfernt

## Repo-Inhalt

Diese Dateien/Ordner gehören direkt in die Root des GitHub-Repositories:

- `.github/workflows/build.yml`
- `lib/`
- `tool/patch_platforms.py`
- `pubspec.yaml`
- `analysis_options.yaml`

## Build

1. Dateien ins Repository übernehmen.
2. `Actions` → `Build HomeClip` → `Run workflow`.
3. Artifacts herunterladen:
   - `HomeClip-Android`
   - `HomeClip-Windows`
   - `HomeClip-iOS-unsigned`

## iOS nach dem Update

Da sich die Local-Network-Konfiguration geändert hat, die alte HomeClip-App auf dem iPhone am besten löschen und die neue IPA frisch installieren. Beim ersten Start bzw. beim Aktivieren des HomeClip-Netzwerks sollte iOS nach Zugriff auf das lokale Netzwerk fragen.
