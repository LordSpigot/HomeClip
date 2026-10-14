HomeClip v0.6.0 – Windows-Freeze-Fix (2026-10-14)

Bestätigter Rückschritt: In der hochgeladenen v0.6.0 war in lib/services/frame_io.dart
noch die alte Schleife enthalten, welche bei fragmentierten TCP-Frames ohne neue Bytes
sofort wieder _scheduleDrain() aufruft und die Dart-Ereignisschleife blockieren kann.

Inhalt dieses Patches:
- lib/services/frame_io.dart  : wartet auf neue TCP-Bytes statt Endlos-Neustart
- test/frame_fragmentation_test.dart : Regressionstest für zerstückelte TCP-Nachrichten

So geht's (OHNE lokale Flutter-Installation):
1. Diese beiden Dateien im Repository exakt unter denselben Pfaden hochladen/ersetzen.
2. Auf GitHub direkt lib/services/frame_io.dart öffnen.
   Prüfen: 'bool _newDataDuringDrain = false;' muss vorhanden sein.
   Prüfen: die frühere Zeile 'if (_buffer.length >= 4 && !_controller.isClosed) _scheduleDrain();' darf NICHT mehr vorkommen.
3. Neuen GitHub-Actions-Lauf NUR mit target: preflight starten.
4. Nur bei grünem Preflight target: windows bauen; iOS/Android nicht neu bauen.
5. In Windows mit verbundenem WLAN mindestens mehrere Minuten auf Hänger prüfen.

Hinweis: Diese Korrektur behebt eine nachgewiesene Busy-Loop im Code.
Sie ist noch nicht auf einem echten Windows-Gerät getestet und schließt andere Fehler nicht aus.
