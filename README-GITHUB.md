<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="branding/homeclip-logo-dark.png">
    <img src="branding/homeclip-logo-light.png" width="112" alt="HomeClip Logo">
  </picture>
</p>

# HomeClip v0.15.0 — GitHub Build (ohne lokale Flutter-Installation)

HomeClip ist eine manuell befüllte, verschlüsselte, masterlose Heimnetz-Ablage für Android, iOS und Windows 11. Die P2P-Synchronisierung bleibt aus v0.4 erhalten.

## Neu in 0.15.0 – Einfügen, Links, zuverlässiger Sync

- **Windows – Bild einfügen ohne Nachfrage:** Liegt ein Bild (Screenshot, „Bild kopieren“
  im Browser) oder im Explorer kopierte Dateien in der Zwischenablage, fügt „Hinzufügen“
  bzw. Strg+V sie sofort hinzu. Nur bei reinem Text kommt wie bisher die Frage mit
  „Anderen Inhalt auswählen“.
- **Links:** Einträge, die nur aus einem Link bestehen, haben neben „Kopieren“ einen Knopf
  „Im Browser öffnen“ (auch im Menü und in der Textansicht).
- **Zwischenablage nur auf dem ersten Gerät:** Text, Link, Bild oder eine einzelne Datei
  von einem anderen Gerät landet automatisch in der Zwischenablage – aber nur auf dem
  ersten Gerät, das es bekommt (wie beim automatischen Speichern). Die anderen Geräte
  lassen ihre Zwischenablage in Ruhe. In der Liste steht „in der Zwischenablage hier“
  bzw. „kopiert auf …“.
- **Sync mit einem Tipp:** Der Sync-Knopf (und Herunterziehen, F5) verbindet sich zuerst neu
  – über die zuletzt bekannten Adressen der Geräte, dann Bonjour – und synchronisiert dann.
  Ist kein Gerät erreichbar, sagt HomeClip das. „Laden“ verbindet sich ebenfalls zuerst.
- **Schneller wieder verbunden:** HomeClip merkt sich die Adressen der anderen Geräte und
  verbindet sich beim Start und beim Zurückkehren in die App sofort direkt.
- **iPhone:** Nach dem Verlassen der App sendet HomeClip noch bis zu ~25 Sekunden weiter
  (iOS-Hintergrundzeit), damit ein gerade hinzugefügtes Foto sicher am PC ankommt.
  Dauerhaft im Hintergrund synchronisieren erlaubt iOS nicht – dafür ist der Windows-PC im
  Infobereich da: Er hält die Dateien und gibt sie an das Handy weiter, sobald HomeClip dort
  geöffnet wird.

## Neu in 0.14.0 – Bilder und Dateien kopieren

- Der Knopf rechts an einem Eintrag kopiert jetzt auch Bilder und Dateien in die
  Zwischenablage (vorher: Speichern). Noch nicht geladen? Dann heißt er
  „Laden und kopieren“ und macht beides in einem Schritt. „Speichern unter …“
  bleibt im Menü (⋯ / Rechtsklick), im Bildbetrachter gibt es zusätzlich „Bild kopieren“.
- Automatisch: Kommt ein **einzelnes** Bild bzw. eine einzelne Datei von einem anderen
  Gerät an, wird sie nach dem automatischen Laden gleich in die Zwischenablage
  kopiert – auch wenn HomeClip erst später geöffnet wird. Mehrere Dateien auf einmal
  werden nicht kopiert. Abschaltbar unter Einstellungen → Automatischer Dateisync.
- Windows: Datei als Datei (Strg+V im Explorer) und Bilder zusätzlich als Bild
  (Paint, Word, WhatsApp …). Android: über HomeClips FileProvider. iPhone: bis 100 MB.

## Neu in 0.13.1 – Tray-Menü über der Taskleiste

- Windows: Das Tray-Menü (Rechtsklick aufs HomeClip-Symbol) öffnet sich jetzt immer
  vollständig oberhalb der Taskleiste, „Beenden“ wird nicht mehr verdeckt – egal ob
  die Taskleiste unten, oben oder seitlich ist und bei jeder Skalierung.
- Umsetzung: `tool/patch_plugins.py` passt nach `flutter pub get` das Plugin
  `tray_manager` an (TPM_WORKAREA + Begrenzung auf den Arbeitsbereich des Monitors).
  Der Workflow ruft das Skript in beiden Windows-Jobs (x64 und arm64) auf.

## Neu in 0.13.0 – Design nach Vercel „Geist“

Optik überarbeitet nach der Vercel-Beschreibung aus [awesome-design-md](https://github.com/VoltAgent/awesome-design-md) (`design-md/vercel/DESIGN.md`). Funktionen und Protokoll sind unverändert – 0.13 verbindet sich mit 0.12.

- **Schrift:** Geist und Geist Mono (Vercel, SIL Open Font License) sind in der App eingebaut – keine Internetverbindung nötig. Überschriften mit 600 statt 700/800 und engerem Zeichenabstand. Technische Angaben – Größen, Uhrzeiten, Zähler, Abschnittsüberschriften, Tastenkürzel – stehen in Mono.
- **Monochrom statt bunt:** Die Hauptaktion ist eine Pille in Textfarbe – weiß auf Schwarz bzw. schwarz auf Weiß („Hinzufügen“, Knöpfe, Schalter, gewählte Filter). Farbe gibt es nur, wo sie etwas bedeutet: Eintragsarten, Online-Status, Warnungen.
- **Logo-Verlauf nur groß:** Violett→Cyan erscheint nur noch als weicher Hintergrund hinter dem Logo (leere Ablage, Einrichtung), nicht mehr auf Knöpfen und Abzeichen.
- **Flächen:** Darkmode echtes Schwarz `#000` mit Karten `#0A0A0A` und Haarlinien `#1F1F1F`, ohne Schatten. Hell: `#FAFAFA` mit weißen Karten und ganz feinen, gestapelten Schatten. Kleinere, einheitliche Rundungen (Karten 12, Eingabefelder 8, Knöpfe als Pille).
- **iPhone: jetzt mindestens iOS 16** (vorher 15). Das Plugin für Video-Vorschaubilder verlangt iOS 16. Betroffen sind nur iPhone 6s/7/SE (1. Gen.), die bei iOS 15 stehen bleiben.
- **iOS-Teilen-Erweiterung:** fester Produktname `ShareExtension.appex` (behebt „Multiple commands produce …/.appex“).
- **Details:** zweifarbiges Wortbild „Home**Clip**“, Filter als Tabs (gewählt = invertiert), Geräte-Anzeige in Mono, Browser-Zugang mit denselben Farben.

## Neu in 0.12.0 – Protokoll 5, Galerie, Ordnung, neues Design

> **Wichtig: alle Geräte gleichzeitig auf 0.12.0 aktualisieren.** Das neue Protokoll 5 ist nicht mit 0.11 kompatibel. Versucht ein altes Gerät sich zu verbinden, zeigt HomeClip oben einen Hinweis mit dessen Adresse. Netzwerkschlüssel und Einträge bleiben erhalten, es muss nichts neu eingerichtet werden.

- **Schnellere Übertragung:** Dateiblöcke gehen binär statt als Base64-Text über das Netz (rund 25 % weniger Daten, kein Umwandeln je Block) und in größeren Stücken (512 KB statt 192 KB).
- **Nur Änderungen syncen:** Jeder Abgleich schickt nur noch die Einträge, die sich seit dem letzten Abgleich mit diesem Gerät geändert haben. Nach einem App-Neustart gibt es einmal einen vollständigen Abgleich. Fehlgeschlagene automatische Downloads werden beim nächsten Abgleich erneut versucht.
- **Stärkere Schlüsselableitung:** Der Netzwerkschlüssel wird mit **Argon2id** (19 MB, 2 Durchläufe) abgeleitet statt einfach gehasht. Kurze, selbst ausgedachte Schlüssel lassen sich so kaum noch durchprobieren. Die Berechnung dauert auf dem Handy etwa eine Sekunde und läuft nur einmal je Gerät (danach zwischengespeichert). Auch der öffentlich sichtbare Bonjour-Name verrät nichts mehr über den Schlüssel.
- **Webserver per QR-Code:** *Als QR-Code zeigen* enthält jetzt einen Einmal-Anmeldecode: Handy scannt, Browser öffnet sich, du bist angemeldet (10 Minuten gültig, nur einmal). Die PIN selbst steht nie in einer Adresse.
- **Ordnung:**
  - **Anheften** (📌, im „…“-Menü): bleibt oben, wird auf allen Geräten angezeigt und nie automatisch gelöscht.
  - **Automatisch aufräumen** (Einstellungen → Ordnung & Speicher): aus, 7, 30 oder 90 Tage. Standard: aus. Beim Einschalten fragt HomeClip vorher, wenn dadurch sofort etwas gelöscht würde.
  - **Belegter Speicher** oben in der Liste und in den Einstellungen.
  - **Mehrere Einträge auf einmal:** am Handy lange drücken, unter Windows „…“ → *Auswählen* (dann Strg+A, Entf). Löschen oder Anheften für alle, Löschen mit *Rückgängig*.
- **Galerie-Ansicht:** Schalter oben rechts (Liste/Raster). Die Galerie zeigt Fotos und Videos als Raster, nach Tagen gruppiert. **Videos laufen direkt in HomeClip** (Abspielen/Pause, Spulen, Ton; Windows: Leertaste und Pfeiltasten). Videos haben jetzt **Vorschaubilder**. Nicht geladene Fotos und Videos werden beim Antippen erst geladen, dann geöffnet.
- **Ordner senden:** *Hinzufügen → Ordner* (Windows auch per Drag & Drop). Der Ordner wird im Hintergrund als `Ordnername.zip` gepackt (Fotos/Videos unkomprimiert, Rest komprimiert) und als ein Eintrag übertragen. Android erlaubt Apps oft keinen Zugriff auf ganze Ordner – dann sagt HomeClip das, und du wählst die Dateien direkt.
- **Neues Design:** echtes Schwarz im Darkmode (OLED: schwarze Pixel bleiben aus), flache dunkelgraue Karten statt Glas-Effekt und Unschärfe, Akzent Violett→Cyan wie im Logo (auch der *Hinzufügen*-Knopf). Der helle Modus ist neutraler und ruhiger. Auch der Browser-Zugang nutzt die neuen Farben.
- Neue Plugins: `archive 4.7.1`, `video_player 2.14.1`, `video_player_win 3.3.1` (Windows), `fc_native_video_thumbnail 4.0.0`.

## Neu in 0.11.1 – Verbindungen selbst reparieren, zuverlässigerer Datei-Push

- **Kein Neustart bei verpasster Geräteerkennung:** Der Netzwerk-Wartungszyklus repariert fehlende DNS-SD/Bonjour-Registrierungen und startet die Suche bei Bedarf erneut. Auch bereits bekannte Dienste werden wiederholt angesprochen, wenn der erste Verbindungsaufbau fehlgeschlagen ist.
- **Wi-Fi-Wechsel und App-Fortsetzen:** Geänderte lokale IP-Adressen lösen eine erneute Registrierung aus; nach dem Fortsetzen einer App wird eine defekte Entdeckung automatisch neu geöffnet.
- **Dateien wirklich aktiv anbieten:** Auch wenn das Zielgerät den Dateieintrag noch gar nicht kennt, bietet HomeClip vollständige Dateien jetzt direkt an. Das hilft insbesondere bei später startenden Geräten und eingeschränkter Erreichbarkeit von Mobilgeräten.
- **Sync-Leistung:** Bis zu drei Geräte werden parallel synchronisiert, ohne dass ein offline stehendes Gerät die übrigen aufhält. Bereits bekannte und erreichbare Geräte erhalten nicht mehr bei jedem Wartungsintervall einen unnötigen Handshake. Unveränderte Sync-Metadaten werden wiederverwendet.
- **Diagnose:** „Verbindung reparieren“ initialisiert DNS-SD neu, ohne die gespeicherten Clips oder den Netzwerkschlüssel anzufassen. Letzte erfolgreiche Synchronisation und Anzahl automatischer Reparaturen erscheinen im Diagnose-Status.
- **Verträglichkeit:** Verschlüsselung und Protokollversion 4 bleiben unverändert. Für optimalen Datei-Push sollten alle Geräte auf 0.11.1 aktualisiert werden.
- **Wichtig:** iOS darf eine vollständig suspendierte App weiterhin nicht dauerhaft im Hintergrund betreiben; außerdem müssen beide Geräte die lokale Netzwerkberechtigung und gegenseitige LAN-Erreichbarkeit besitzen.

## Neu in 0.11.0 – Teilen, QR-Einrichtung, Benachrichtigungen, Infobereich, neues Logo

- **„Teilen → HomeClip“:** In Galerie, Dateien, Browser usw. auf *Teilen* tippen und HomeClip wählen – Fotos, Videos, Dateien, Texte und Links landen direkt in der Ablage (mehrere auf einmal möglich).
  - **Android:** fertig eingebaut.
  - **iPhone (experimentell):** eigene Share-Extension. Schaltbar im Build über `ios_share_extension` (Standard: an). Die Inhalte werden übernommen, sobald HomeClip geöffnet wird. Falls der iOS-Build damit Probleme macht: Häkchen weg und neu bauen.
- **Einrichtung per QR-Code:** Auf einem eingerichteten Gerät *Einstellungen → Neues Gerät hinzufügen* (mit Warnhinweis, weil der Code den Netzwerkschlüssel enthält). Auf dem neuen Handy *„QR-Code eines Geräts scannen“*. Windows hat keinen Scanner: *Link kopieren* und ins Schlüsselfeld einfügen – das Feld akzeptiert `homeclip://join?…`-Links und reine Schlüssel. Zusätzlich lässt sich die Webserver-Adresse als QR-Code zeigen.
- **Benachrichtigung bei neuen Einträgen** von anderen Geräten, wenn HomeClip nicht im Vordergrund ist (mehrere werden zusammengefasst; der Verlauf beim ersten Sync mit einem neuen Gerät löst keine aus). Schalter unter *Einstellungen → Benachrichtigungen*. Am nützlichsten auf Windows; auf Handys nur, solange HomeClip im Hintergrund noch läuft (Android mit dem Bereitstellungs-Dienst, iPhone kurz nach dem Wegwechseln).
- **Windows:**
  - **Drag & Drop:** Dateien ins Fenster ziehen (Ordner werden übersprungen).
  - **Infobereich (neben der Uhr):** „X“ blendet das Fenster nur aus, HomeClip synchronisiert weiter. Linksklick aufs Symbol öffnet, Rechtsklick: *Öffnen / Jetzt synchronisieren / Beenden*.
  - **„Mit Windows starten“** (Einstellungen → Windows, Standard aus): startet unsichtbar im Infobereich. Die Deinstallation entfernt den Autostart wieder.
- **Neues Logo:** Metall-Büroklammer als Punkt eines WLAN-Symbols auf fast schwarzer (OLED-)Kachel – gleich in hellem und dunklem Modus, auch App-Symbol, Startbild, Browser-Favicon und Benachrichtigungs-Symbol (Android).
- Neue Plugins: `desktop_drop 0.7.0`, `window_manager 0.5.0`, `tray_manager 0.5.3`, `flutter_local_notifications 22.3.3` (Android: Core-Library-Desugaring, spielt `tool/patch_platforms.py` ein), `qr_flutter 4.1.0`, `mobile_scanner 7.5.0` (Kamera-Text für iOS wird eingetragen), `path_provider_foundation 2.6.0`.

## Neu in 0.10.0 – Speichern beim ersten Empfänger, Mehrfachauswahl

- **Nur das erste Empfänger-Gerät speichert:** Öffnest du HomeClip auf einem Gerät, lädt es neue Dateien (bis zur eingestellten Größengrenze) und speichert sie automatisch – aber nur, wenn noch kein anderes Gerät das getan hat. Das wird an alle Geräte weitergegeben („gespeichert auf Windows-PC“ in der Liste); die anderen speichern dann nicht mehr. Der Absender zählt nie als Empfänger.
  - **Windows:** Fotos *und* Dateien nach **Downloads\HomeClip** (vorher Bilder\HomeClip, nur Fotos).
  - **iPhone/Android:** Fotos in Fotos-App bzw. Galerie-Album „HomeClip“; andere Dateien bleiben in HomeClip.
  - Schalter: Einstellungen → Automatischer Dateisync → „Empfangenes automatisch speichern“.
- **Mehrere Fotos/Videos/Dateien auf einmal** auswählen; jede wird ein eigener Eintrag, danach eine Sammelmeldung („5 Fotos hinzugefügt · 1 übersprungen“).
- **Android sendet im Hintergrund weiter:** Nach dem Hinzufügen hält ein Dienst mit Benachrichtigung („3 Dateien werden für deine Geräte bereitgestellt“) HomeClip aktiv, bis ein anderes Gerät die Dateien hat – höchstens 30 Minuten, oder bis du HomeClip aus den letzten Apps wischst. Beim ersten Mal fragt Android 13+ nach der Erlaubnis für Benachrichtigungen (ohne sie läuft der Dienst trotzdem, nur unsichtbar). Auf dem iPhone ist so etwas von Apple nicht erlaubt – dort HomeClip offen lassen, bis die Datei drüben ist.
- Alle Geräte auf 0.10.0 aktualisieren, sonst kennt das andere Gerät die „gespeichert“-Markierung nicht.

## Neu in 0.9.1 – Fotos werden nicht mehr verwechselt

- **Prüfsumme pro Datei:** Beim Hinzufügen berechnet HomeClip einen SHA-256-Fingerabdruck des Inhalts. Jedes empfangende Gerät prüft ihn; passt der Inhalt nicht exakt, wird die Datei verworfen und neu übertragen. Ein Foto kann damit nie mehr mit dem Inhalt eines anderen angezeigt werden.
- **Eindeutige Namen:** Handys geben Fotos oft denselben Namen (Safari „image.jpg“, iPhone-Live-Fotos/„FullSizeRender“). Solche und bereits vergebene Namen werden zu „Foto 2026-10-24 20.15.03.jpg“ (Videos „Video …“, andere Dateien „Name (2).pdf“).
- **Kein Wiederverwenden alter Auswahl-Dateien:** Die Zwischendateien der Dateiauswahl werden vor jeder Auswahl gelöscht (das iPhone verwendet dort feste Namen).
- Wird exakt derselbe Inhalt nochmals hinzugefügt, meldet HomeClip „Diese Datei ist schon in der Ablage“ statt eine Kopie anzulegen.
- Schon vorhandene doppelte Einträge bitte einmal löschen und neu hinzufügen (ältere Einträge haben noch keine Prüfsumme). Alle Geräte auf 0.9.1 aktualisieren.

## Neu in 0.9.0 – Akkustand der Geräte

- **Geräteübersicht** (Gerätezähler oben antippen): zu jedem Gerät Akkustand in %, Balken und Zustand (lädt / voll / Akkubetrieb / angesteckt, lädt nicht / Netzbetrieb bei PCs ohne Akku). Beim Laden zusätzlich **„voll in …“**.
- **Abfrage:** beim Öffnen der Übersicht und alle 30 s, solange sie offen ist, plus Knopf **„Jetzt anpingen“**. Ältere Werte zeigen ihr Alter („vor 5 min“), wenn ein Gerät gerade nicht erreichbar ist.
- **Restladezeit:** Android 9+ liefert sie exakt vom System. iPhone und Windows haben dafür keine Schnittstelle – dort wird sie aus dem Ladeverlauf **geschätzt** („ca. 40 min“; braucht ein paar Minuten Laden mit offener App; über 80 % wird mit halber Ladegeschwindigkeit gerechnet, weil Akkus dort langsamer laden).
- **Warnung bei niedrigem Akku:** Fällt ein anderes Gerät im Akkubetrieb auf 15 % oder weniger, erscheint in HomeClip eine Meldung (einmal, erst wieder nach Laden bzw. über 20 %). Dafür schickt jedes Gerät seinen Akkustand bei jedem Sync mit (wenige Bytes).
- Akkuwerte gehen nur an Geräte mit demselben Netzwerkschlüssel. Geräte mit älterer HomeClip-Version werden als solche angezeigt.
- Neu: Plugin `battery_plus: 7.1.2`; Android-Restzeit über einen kleinen Kanal in `MainActivity` (spielt `tool/patch_platforms.py` ein).

## Neu in 0.8.0 – einheitliches Logo, Auto-Sichern, Webserver

**Ein Logo überall, hell und dunkel**
- Android, iOS und Windows zeigen jetzt dasselbe Icon in denselben Proportionen (auf Android war das Haus bisher deutlich größer, die Kachel ohne Lichtschimmer).
- **Dunkle Variante auf allen Plattformen:** iOS (Dark-Mode-Icon jetzt dieselbe dunkle Kachel statt transparent), Android (Launcher-Icon und Splash mit `night`-Ressourcen; zusätzlich farbanpassbares Themen-Icon ab Android 13), Windows (Fenster- und Taskleistensymbol wechselt live mit dem Windows-Design; das Datei-Symbol im Explorer bleibt hell, weil Windows für Desktop-Apps keine Design-abhängigen Datei-Icons kennt). In der App wechselt das Logo wie bisher automatisch.
- Neu erzeugen: `python3 tool/branding/generate_icons.py` (Quelle: `tool/branding/logo.py`).

**Automatisch laden und sichern**
- Neue Dateien werden bei geöffneter App sofort geladen – bis zur eingestellten Grenze (10/50/200 MB). **Behoben:** Eine geänderte Grenze (und ein neuer Gerätename) wirkte bisher erst nach einem Neustart; jetzt sofort, bereits gelistete Dateien werden direkt nachgeladen.
- **Neue Fotos automatisch sichern** (Einstellungen → Automatischer Dateisync, standardmäßig an): Fotos von deinen anderen Geräten landen nach dem Empfang in der **Fotos-App** (iPhone), der **Galerie im Album „HomeClip“** (Android) bzw. in **Bilder\HomeClip** (Windows). Nur Fotos, die ab dem Einschalten neu dazukommen – die bisherige Ablage wird nicht in die Galerie kopiert. Jedes Foto wird nur einmal gesichert.

**Webserver im Heimnetz**
- Einstellungen → **Webserver im Heimnetz** → „Ablage im Browser freigeben“. Angezeigt werden Adresse(n) wie `http://192.168.x.x:8642` und eine **6-stellige PIN** (bei jedem Start neu, per Knopf erneuerbar – meldet alle Browser ab).
- Im Browser (jedes Gerät im WLAN, ohne App): Einträge ansehen und durchsuchen, Texte kopieren, Bilder vergrößern, Videos abspielen, Dateien laden, Dateien und Texte **hochladen** (auch per Drag & Drop). Hochgeladenes wird mit allen HomeClip-Geräten synchronisiert. Noch nicht vorhandene Dateien lassen sich „auf das Gerät holen“.
- **Schutz:** PIN, Sitzungs-Cookie (HttpOnly, SameSite=Strict), Sperre nach 5 Fehlversuchen für 1 Minute, nur Anfragen aus privaten Netzen, strikte Content-Security-Policy, hochgeladene Dateien werden nie als Webseite ausgeführt. Verbindung ist **http (unverschlüsselt)** – nur im eigenen Heimnetz verwenden.
- **Schließt sich mit der App:** Der Server wird nie gespeichert – nach dem Beenden ist er aus. Auf Handys pausiert er im Hintergrund (iOS/Android würden ihn ohnehin einfrieren) und läuft beim Zurückkehren weiter; unter Windows läuft er auch minimiert.
- Windows: Bei der ersten Freigabe fragt die Firewall evtl. nach – „Zulassen“ (privates Netzwerk). Die optionale Firewall-Regel des Installers gilt jetzt für HomeClip insgesamt statt nur für Port 45873.

**Sonst**
- Webserver-Symbol in der Kopfzeile, solange er läuft (Tooltip zeigt die PIN).
- Neue Tests für PIN-Login, Sitzung, CSRF-Schutz und Schließen des Ports.

## Neu in 0.7.1 – Korrekturen

- **Android/alle – Hänger beim Logo:** Die App zeichnet jetzt sofort eine eigene Startanzeige und lädt danach Schritt für Schritt (Ablage, Gerätename, Einstellungen). Dauert der Start länger, steht darunter, woran sie gerade arbeitet; hängt oder scheitert ein Schritt, erscheint eine Fehlermeldung mit „Fehlerdetails kopieren“. Der Gerätename blockiert den Start höchstens 5 s, Edge-to-Edge wird erst nach dem ersten Bild aktiviert.
- **iPhone-Fotos:** werden als JPEG statt HEIC übernommen, damit Windows sie anzeigen kann (gilt für neu hinzugefügte Fotos).
- Gefundene Geräte werden über ihre IP-Adresse statt über den `.local`-Namen angesprochen (zuverlässiger unter Windows/Android).
- Keine doppelten Downloads mehr, wenn eine Datei parallel per Push ankommt.

## Neu in 0.7.0 – Optimierung für Windows, iOS und Android

**Alle Plattformen (Sync & Stabilität)**
- **Kein manuelles Aktualisieren mehr:** Wer etwas hinzufügt oder löscht, schickt den neuen Stand sofort selbst an alle Geräte (statt nur anzustupsen und auf Abholen zu hoffen); Sicherheitsabgleich alle 20 s.
- **Dateien werden aktiv übertragen (Push):** Fehlt einem Gerät ein Foto/eine Datei, schickt das Gerät, das sie hat, sie selbst hinüber. Bisher musste der Empfänger sie abholen – das scheiterte z. B., wenn Windows ein Foto vom inzwischen gesperrten iPhone laden wollte. Die Größengrenze des Empfängers gilt weiter. Schlägt „Laden“ fehl, nennt die Meldung jetzt den Grund pro Gerät.
- **Sync-Endlosschleife behoben:** Bisher beantwortete jedes Gerät einen eingehenden Sync mit einem eigenen Sync – zwei Geräte synchronisierten sich dadurch pausenlos gegenseitig (dauerhafte CPU-, Netz- und Akkulast – vermutlich eine Mitursache der Hänger unter Windows). Jetzt wird nur noch bei echten Änderungen weitergegeben.
- **Downloads zuverlässig:** Fehlt eine Datei auf der Gegenstelle, hing der Download bisher bis zu 10 Minuten. Eine abgebrochene Verbindung wurde als Erfolg gewertet und eine **abgeschnittene Datei** gespeichert. Jetzt: sofortiger Abbruch, Größenprüfung, 30-s-Leerlauf-Wächter, keine Doppel-Downloads.
- Die letzten Datenpakete vor Verbindungsende gehen nicht mehr verloren (letzter Datei-Chunk / „done“).
- Automatische Downloads laufen nicht mehr im 12-s-Sync-Timeout – große Dateien ließen Geräte vorher nach drei Versuchen aus der Liste verschwinden.
- Verschlüsselung großer Pakete (Dateien, lange Listen) läuft in einem **Hintergrund-Isolate** statt im UI-Thread → kein Ruckeln bei Übertragungen.
- Schnellerer Empfangspuffer (statt O(n)-Kopie pro Paket), größere Dateiblöcke, Frame-Limit 2 MB → 32 MB (lange Textverläufe brachen den Sync sonst dauerhaft ab). Texte max. 200.000 Zeichen, auch bei manueller Eingabe.
- Index-Schreibvorgänge werden serialisiert (unter Windows konnten parallele Schreibzugriffe mit „Datei in Verwendung“ scheitern).
- Weniger Neuaufbau der Oberfläche: Die App-Hülle baut nur noch bei Design-/Einrichtungswechsel neu, Netzwerkereignisse werden gebündelt, die Liste wird nur nach Änderungen neu sortiert, keine Datei-Prüfung pro Listenzeile mehr.
- Bildbetrachter dekodiert Fotos passend zur Bildschirmgröße statt in voller Kameraauflösung (48-MP-Fotos brauchten ~190 MB RAM).
- Protokoll unverändert (v4) – 0.6.x-Geräte bleiben kompatibel; für die Vorteile alle Geräte aktualisieren.

**Android**
- **Stabile App-Signatur:** Bisher wurde jede CI-APK mit einem neuen Debug-Schlüssel signiert → Updates ließen sich nicht installieren, nur nach Deinstallation (= Datenverlust). Siehe „Android-Updates“ unten.
- Vorhersagende Zurück-Geste aktiviert (die Seitenübergänge dafür waren schon da, das Manifest-Flag fehlte).
- Edge-to-Edge auf allen Android-Versionen (einheitlich zu Android 15+).
- Glas-Panels ohne teuren Hintergrund-Blur → flüssigeres Scrollen auf Mittelklasse-Geräten.
- Kein periodischer Netzwerk-Abgleich mehr im Hintergrund (Akku).

**iOS**
- Nach Rückkehr aus dem Hintergrund wird der von iOS geschlossene TCP-Server automatisch neu gestartet, Adressen und Direktverbindungen werden aufgefrischt.
- Kein periodischer Abgleich im Hintergrund.
- Toter Code eines nie implementierten nativen iOS-Kanals entfernt.

**Windows**
- **Branding wurde bisher gar nicht angewendet:** Der Windows-CI-Job rief `patch_platforms.py` nie auf (Icon, Fenstertitel „HomeClip“, Mindestgröße fehlten). Behoben.
- **Nur eine Instanz:** Ein zweiter Start holt das laufende Fenster nach vorn, statt mit „Port 45873 belegt“ zu scheitern.
- **Visual-C++-Laufzeit wird mitgeliefert** – HomeClip startet auch auf PCs ohne „VC++ Redistributable“.
- Installer: deutsch, schließt laufendes HomeClip beim Update, optional (bei Installation „für alle Benutzer“) Firewall-Regel nur fürs **private** Netz.
- Hinweis „Rechtsklick für Aktionen“ statt „Wischen“ auf dem Desktop.

**Build**
- Artefaktnamen tragen jetzt die echte Version (vorher fest „v0.5.0“); Preflight prüft die Versionsgleichheit und probt die Android- und Windows-Patches.

### Android-Updates ohne Neuinstallation (einmalig einrichten)

1. GitHub → Actions → Build HomeClip → **Run workflow** → **target: android-keystore**.
2. Artifact **HomeClip-Android-Keystore-GEHEIM** herunterladen, `LIESMICH.txt` folgen: drei Repository-Secrets anlegen (`HOMECLIP_KEYSTORE_BASE64`, `HOMECLIP_KEYSTORE_PASSWORD`, `HOMECLIP_KEY_ALIAS`), `homeclip-release.jks` + Passwort sicher aufbewahren, Artifact löschen.
3. Ab dann wird jede APK gleich signiert. Die **erste** so signierte APK einmalig nach Deinstallation der alten App installieren; danach installieren sich alle Updates darüber.

Ohne Secrets baut der Workflow weiter wie bisher (mit Warnung).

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
- Windows: ZIP weiterhin vorhanden, optionaler **HomeClip-Windows-Setup-v0.10.0.exe** (Inno Setup, Startmenü-Eintrag, Deinstallation). Das ist eine normale installierbare Windows-Desktop-App, **kein Microsoft-Store-/MSIX-Paket**.

## GitHub verwenden

1. Den *Inhalt* von `HomeClip/` in die Repository-Wurzel hochladen/ersetzen. Die alte `tool/patch_platforms.py` ersetzen und den neuen Ordner `branding/` mit hochladen.
2. GitHub → Actions → Build HomeClip → **Run workflow** → **target: preflight**. Erst warten, bis `flutter pub get`, `flutter analyze`, `flutter build bundle --release`, `flutter test`, Versions-/Branding-Prüfung und Plattform-Patch-Prüfung grün sind.
3. Anschließend **target: android**, **windows**, **ios** oder **all** wählen. `all` führt die Jobs nacheinander aus (Android → Windows → iOS), um bezahlte macOS-Minuten erst am Ende auszugeben.
4. Unter **Artifacts** die entsprechenden Ausgaben herunterladen.

## Installieren

- Android: APK installieren (Updates siehe „Android-Updates“ oben).
- Windows: `HomeClip-Windows-v0.10.0-x64.zip` entpacken oder die Setup-EXE verwenden (falls sie erfolgreich erzeugt wurde). Der Windows-Installer ist nicht digital signiert und kann deshalb SmartScreen-Warnungen auslösen.
- iOS: Ausgabe `HomeClip-iOS-v0.10.0-unsigned.ipa`. Die unsigned IPA ist **nicht direkt installierbar**; ein iPhone benötigt eine gültige Signatur vor der Installation.
- Beim ersten Speichern in Fotos fragt iOS die erforderliche Fotomediathek-Berechtigung an. **Speichern unter** öffnet den iOS-Dokumentenpicker.

## Technische Grenzen und Kosten

- Ohne native iOS-Share-Extension kann HomeClip aktuell nur **Text aus der Zwischenablage** direkt vorschlagen; Fotos/Videos aus der Zwischenablage nicht. Medien bleiben über die Dateiauswahl verfügbar.
- Die Liquid-Glass-Oberfläche ist Flutter-eigenes Glasdesign, keine 1:1-Implementierung der proprietären iOS-Systemkomponenten.
- Die P2P-Erkennung im realen LAN hängt weiterhin von den Betriebssystemfreigaben und der Netzkonfiguration ab. v0.5/v0.6 verändern die Netzwerkarchitektur nicht.
- **Keine Zusicherung eines erfolgreichen Plattformbuilds ohne CI.** Diese Projektdateien werden vor Veröffentlichung statisch kontrolliert; `preflight` ist der verbindliche Compilercheck.
- iOS benötigt einen GitHub-macOS-Runner für das Erzeugen der unsigned `.ipa`; das ist üblicherweise der teuerste Job. Für Microsoft-Store-MSIX ist weitere Signierungs-/Veröffentlichungseinrichtung nötig.

## Version erhöhen

Version an drei Stellen gleich halten (die Preflight-Stufe prüft das): `pubspec.yaml`, `lib/version.dart` und der Default in `tool/homeclip.iss`. Der Workflow liest die Version automatisch aus `pubspec.yaml`.
