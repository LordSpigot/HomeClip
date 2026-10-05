# HomeClip – GitHub-only Build

Du brauchst lokal **kein Flutter, kein Android Studio und kein Xcode**.

## Hochladen

Lade den **Inhalt dieses `HomeClip`-Ordners** in die Root deines GitHub-Repositories.

In der Repo-Root müssen danach direkt diese Einträge sichtbar sein:

- `.github/workflows/build.yml`
- `lib/`
- `tool/patch_platforms.py`
- `pubspec.yaml`
- `analysis_options.yaml`

## Build starten

1. GitHub-Repository öffnen.
2. `Actions` öffnen.
3. Workflow `Build HomeClip` auswählen.
4. `Run workflow` anklicken.
5. Auf den gestarteten Run klicken.
6. Wenn alle Jobs fertig sind, unten unter `Artifacts` herunterladen:
   - `HomeClip-Android`
   - `HomeClip-Windows`
   - `HomeClip-iOS-unsigned`

Die GitHub-Runner installieren Flutter selbst und erzeugen auch die Android-/Windows-/iOS-Projektgerüste selbst.

## Wichtig zu iOS

`HomeClip-iOS-unsigned.ipa` ist absichtlich nicht signiert.
Auf einem normalen iPhone muss eine IPA vor der Installation noch mit einer gültigen Signatur versehen werden.
