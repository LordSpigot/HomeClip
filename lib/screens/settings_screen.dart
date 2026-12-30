import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../pairing/join_link.dart';
import '../services/app_controller.dart';
import '../services/desktop_service.dart';
import '../services/export_service.dart';
import '../theme/app_theme.dart';
import '../version.dart';
import '../widgets/format.dart';
import '../widgets/glass_surface.dart';
import '../widgets/homeclip_logo.dart';
import 'network_diagnostics_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    // Pushed routes are not rebuilt by MaterialApp, so listen explicitly.
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final settings = controller.settings!;
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    final desktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;

    return GlassBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Einstellungen'),
          flexibleSpace: const GlassBarBackground(),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              children: [
                const SectionLabel('Darstellung'),
                GlassSurface(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _ThemePreview(
                              dark: false,
                              selected: settings.themeMode == 'light',
                              onTap: () => controller.setTheme('light'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _ThemePreview(
                              dark: true,
                              selected: settings.themeMode == 'dark',
                              onTap: () => controller.setTheme('dark'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: 'system',
                            icon: Icon(Icons.brightness_auto_rounded),
                            label: Text('System'),
                          ),
                          ButtonSegment(
                            value: 'light',
                            icon: Icon(Icons.light_mode_rounded),
                            label: Text('Hell'),
                          ),
                          ButtonSegment(
                            value: 'dark',
                            icon: Icon(Icons.dark_mode_rounded),
                            label: Text('Dunkel'),
                          ),
                        ],
                        selected: {settings.themeMode},
                        onSelectionChanged: (s) => controller.setTheme(s.first),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Logo, App-Icon und Startbildschirm wechseln automatisch zur dunklen Variante.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SectionLabel('Gerät'),
                GlassSurface(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    leading: Icon(Icons.smartphone_rounded, color: theme.colorScheme.primary),
                    title: Text(settings.deviceName),
                    subtitle: const Text('Gerätename · automatisch erkannt'),
                    trailing: IconButton(
                      tooltip: 'Neu erkennen',
                      icon: const Icon(Icons.refresh_rounded),
                      onPressed: () async {
                        await controller.redetectDeviceName();
                        if (context.mounted) _snack(context, 'Gerätename neu erkannt');
                      },
                    ),
                  ),
                ),
                const SectionLabel('Netzwerk'),
                GlassSurface(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.devices_rounded,
                          color: controller.peerCount > 0 ? palette.online : palette.muted,
                        ),
                        title: Text(
                          controller.peerCount == 1
                              ? '1 Gerät online'
                              : '${controller.peerCount} Geräte online',
                        ),
                        subtitle: Text(controller.networkStatus),
                      ),
                      const Divider(indent: 16, endIndent: 16),
                      ListTile(
                        leading: const Icon(Icons.key_rounded),
                        title: const Text('Netzwerkschlüssel'),
                        subtitle: Text('•••••••••••• · Raum ${controller.roomHash}'),
                        trailing: IconButton(
                          tooltip: 'Schlüssel kopieren',
                          icon: const Icon(Icons.copy_rounded),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: settings.networkKey));
                            if (context.mounted) {
                              _snack(context, 'Schlüssel kopiert – auf dem neuen Gerät einfügen');
                            }
                          },
                        ),
                      ),
                      const Divider(indent: 16, endIndent: 16),
                      ListTile(
                        leading: const Icon(Icons.qr_code_2_rounded),
                        title: const Text('Neues Gerät hinzufügen'),
                        subtitle: const Text('QR-Code zeigen und mit dem neuen Gerät scannen'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _showJoinCode(context, settings.networkKey),
                      ),
                      const Divider(indent: 16, endIndent: 16),
                      ListTile(
                        leading: const Icon(Icons.radar_rounded),
                        title: const Text('Netzwerkdiagnose & Direktverbindung'),
                        subtitle: const Text('DNS-SD, IP-Adressen und Verbindungsfehler prüfen'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => NetworkDiagnosticsScreen(controller: controller),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (controller.lastError != null) ...[
                  const SizedBox(height: 10),
                  GlassSurface(
                    tint: theme.colorScheme.errorContainer.withValues(alpha: .6),
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      leading: Icon(Icons.error_outline_rounded, color: theme.colorScheme.error),
                      title: const Text('Netzwerkfehler'),
                      subtitle: Text(controller.lastError!),
                    ),
                  ),
                ],
                const SectionLabel('Automatischer Dateisync'),
                GlassSurface(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Dateien bis zu dieser Größe werden automatisch übertragen. Größere '
                        'Videos/Dateien erscheinen sofort in der Liste und werden erst mit '
                        '„Laden“ geholt.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      SegmentedButton<int>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: 10 * 1024 * 1024, label: Text('10 MB')),
                          ButtonSegment(value: 50 * 1024 * 1024, label: Text('50 MB')),
                          ButtonSegment(value: 200 * 1024 * 1024, label: Text('200 MB')),
                        ],
                        selected: {settings.autoDownloadBytes},
                        onSelectionChanged: (s) => controller.setAutoDownloadBytes(s.first),
                      ),
                      if (ExportService.supportsAutoSave) ...[
                        const SizedBox(height: 8),
                        const Divider(),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: settings.autoSavePhotos,
                          onChanged: controller.setAutoSavePhotos,
                          title: const Text('Empfangenes automatisch speichern'),
                          subtitle: Text(
                            'Hier: ${ExportService.autoSaveTargetLabel}. Gespeichert wird nur '
                            'auf dem ersten Gerät, das die Datei empfängt – deine anderen '
                            'Geräte speichern sie dann nicht noch einmal.'
                            '${controller.autoSaveError != null ? '\nLetzter Fehler: ${controller.autoSaveError}' : ''}',
                          ),
                        ),
                      ],
                      if (controller.canCopyFiles) ...[
                        const SizedBox(height: 8),
                        const Divider(),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: settings.autoCopyFiles,
                          onChanged: controller.setAutoCopyFiles,
                          title: const Text('Empfangenes in die Zwischenablage'),
                          subtitle: const Text(
                            'Text, Link, Bild oder eine einzelne Datei von einem anderen Gerät '
                            'landet gleich in der Zwischenablage – einfach einfügen. Nur das '
                            'erste Gerät, das es bekommt, übernimmt es; bei mehreren Dateien '
                            'auf einmal nicht.',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SectionLabel('Ordnung & Speicher'),
                GlassSurface(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Builder(builder: (context) {
                        final usage = controller.storageUsage;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.storage_rounded),
                          title: Text('${formatBytes(usage.totalBytes)} auf diesem Gerät belegt'),
                          subtitle: Text(
                            '${usage.fileCount} ${usage.fileCount == 1 ? 'Datei' : 'Dateien'} '
                            '(${formatBytes(usage.fileBytes)}) · Texte ${formatBytes(usage.textBytes)}. '
                            'Löschen gibt den Platz auf allen Geräten frei.',
                          ),
                        );
                      }),
                      const Divider(),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.auto_delete_outlined),
                        title: const Text('Automatisch aufräumen'),
                        subtitle: const Text(
                          'Löscht ältere Einträge auf allen Geräten. Angeheftete (📌) '
                          'bleiben immer erhalten.',
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SegmentedButton<int>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 0, label: Text('Aus')),
                            ButtonSegment(value: 7, label: Text('7 Tage')),
                            ButtonSegment(value: 30, label: Text('30 Tage')),
                            ButtonSegment(value: 90, label: Text('90 Tage')),
                          ],
                          selected: {settings.cleanupDays},
                          onSelectionChanged: (value) async {
                            final days = value.first;
                            if (days > 0) {
                              final old = controller.items
                                  .where((i) =>
                                      !i.pinned &&
                                      i.createdAt.isBefore(DateTime.now().toUtc().subtract(Duration(days: days))))
                                  .length;
                              if (old > 0) {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    title: const Text('Jetzt aufräumen?'),
                                    content: Text(
                                      '$old ${old == 1 ? 'Eintrag ist' : 'Einträge sind'} älter als $days Tage '
                                      'und ${old == 1 ? 'wird' : 'werden'} sofort auf allen Geräten gelöscht.',
                                    ),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
                                      FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Aufräumen')),
                                    ],
                                  ),
                                );
                                if (ok != true) return;
                              }
                            }
                            await controller.setCleanupDays(days);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SectionLabel('Benachrichtigungen'),
                GlassSurface(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: settings.notifyNewItems,
                    onChanged: controller.setNotifyNewItems,
                    secondary: const Icon(Icons.notifications_active_rounded),
                    title: const Text('Bei neuen Einträgen benachrichtigen'),
                    subtitle: Text(
                      Platform.isWindows
                          ? 'Wenn ein anderes Gerät etwas hinzufügt und HomeClip im '
                              'Hintergrund oder im Infobereich läuft.'
                          : 'Wenn ein anderes Gerät etwas hinzufügt, während HomeClip im '
                              'Hintergrund noch aktiv ist.',
                    ),
                  ),
                ),
                if (DesktopService.supported) ...[
                  const SectionLabel('Windows'),
                  GlassSurface(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Column(
                      children: [
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: controller.autostart,
                          onChanged: controller.desktop == null ? null : controller.setAutostart,
                          secondary: const Icon(Icons.power_settings_new_rounded),
                          title: const Text('Mit Windows starten'),
                          subtitle: const Text(
                            'HomeClip startet unsichtbar im Infobereich und ist sofort '
                            'für deine anderen Geräte erreichbar.',
                          ),
                        ),
                        const Divider(),
                        const ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.keyboard_arrow_up_rounded),
                          title: Text('Schließen = in den Infobereich'),
                          subtitle: Text(
                            '„X“ blendet das Fenster aus, HomeClip synchronisiert weiter. '
                            'Beenden über das HomeClip-Symbol neben der Uhr (Rechtsklick).',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SectionLabel('Webserver im Heimnetz'),
                _WebServerPanel(controller: controller),
                if (desktop) ...[
                  const SectionLabel('Tastenkürzel'),
                  GlassSurface(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Column(
                      children: const [
                        _Shortcut(keys: 'Strg + V', label: 'Zwischenablage hinzufügen'),
                        _Shortcut(keys: 'Strg + N', label: 'Neuen Text schreiben'),
                        _Shortcut(keys: 'Strg + F', label: 'Ablage durchsuchen'),
                        _Shortcut(keys: 'F5', label: 'Synchronisieren'),
                        _Shortcut(keys: 'Ziehen & Ablegen', label: 'Dateien oder Ordner ins Fenster ziehen'),
                        _Shortcut(keys: 'Strg + A / Entf', label: 'In der Auswahl: alle wählen / löschen'),
                        _Shortcut(keys: 'Rechtsklick', label: 'Aktionen für einen Eintrag'),
                        _Shortcut(keys: 'Gedrückt halten', label: 'Aktionen per Touch'),
                      ],
                    ),
                  ),
                ],
                const SectionLabel('Über'),
                GlassSurface(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const HomeClipLogo(size: 48),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('HomeClip $appVersion', style: theme.textTheme.titleMedium),
                            const SizedBox(height: 4),
                            Text(
                              'Masterlos: Jedes Gerät hält seinen eigenen Stand und übernimmt '
                              'neuere Änderungen. Löschungen werden als Tombstones '
                              'synchronisiert, damit alte Offline-Geräte nichts wiederherstellen.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Future<void> _showJoinCode(BuildContext context, String networkKey) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded),
        title: const Text('Einrichtungs-Code zeigen?'),
        content: const Text(
          'Der QR-Code enthält deinen Netzwerkschlüssel. Wer ihn scannt, sieht '
          'deine ganze Ablage. Nur für deine eigenen Geräte zeigen.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Zeigen')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Neues Gerät hinzufügen'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _QrBox(data: JoinLink.build(networkKey)),
              const SizedBox(height: 14),
              const Text(
                'Auf dem neuen Gerät HomeClip installieren, öffnen und '
                '„QR-Code eines Geräts scannen“ tippen. Auf Windows: Link kopieren '
                'und ins Schlüsselfeld einfügen.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: JoinLink.build(networkKey)));
              if (context.mounted) _snack(context, 'Einrichtungs-Link kopiert');
            },
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: const Text('Link kopieren'),
          ),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fertig')),
        ],
      ),
    );
  }

  static void _snack(BuildContext context, String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }
}

/// Miniature of the app in light or dark mode, showing the matching logo.
class _ThemePreview extends StatelessWidget {
  const _ThemePreview({required this.dark, required this.selected, required this.onTap});

  final bool dark;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = dark ? AppTheme.darkPalette : AppTheme.lightPalette;
    final ink = dark ? const Color(0xFFECEEF6) : const Color(0xFF14161C);
    final border = selected ? theme.colorScheme.primary : palette.hairline;
    return Semantics(
      button: true,
      selected: selected,
      label: dark ? 'Dunkles Design' : 'Helles Design',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.canvas,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border, width: selected ? 2 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  HomeClipLogo(
                    size: 26,
                    variant: dark ? HomeClipLogoVariant.dark : HomeClipLogoVariant.light,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      dark ? 'Dunkel' : 'Hell',
                      style: TextStyle(color: ink, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (selected) Icon(Icons.check_circle_rounded, size: 18, color: theme.colorScheme.primary),
                ],
              ),
              const SizedBox(height: 10),
              for (final w in const [1.0, 0.7])
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: FractionallySizedBox(
                    widthFactor: w,
                    child: Container(
                      height: 14,
                      decoration: BoxDecoration(
                        color: palette.card,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: palette.cardBorder),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({required this.keys, required this.label});
  final String keys;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: palette.canvas,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: palette.hairline),
            ),
            child: Text(keys, style: AppTheme.mono(context, size: 12, weight: FontWeight.w500, color: theme.colorScheme.onSurface)),
          ),
        ],
      ),
    );
  }
}

/// Switch + addresses + PIN for the browser access.
class _WebServerPanel extends StatelessWidget {
  const _WebServerPanel({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    final running = controller.webRunning;
    final urls = controller.webUrls;
    return GlassSurface(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: running || controller.webStarting,
            onChanged: controller.webStarting ? null : controller.setWebServer,
            secondary: Icon(
              Icons.language_rounded,
              color: running ? palette.online : palette.muted,
            ),
            title: const Text('Ablage im Browser freigeben'),
            subtitle: Text(
              running
                  ? 'Aktiv – schließt automatisch, wenn HomeClip beendet wird.'
                  : 'Andere Geräte im WLAN öffnen deine Ablage im Browser: ansehen, '
                      'laden und hochladen. Mit PIN geschützt.',
            ),
          ),
          if (controller.webError != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                controller.webError!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (running) ...[
            const SizedBox(height: 8),
            if (urls.isEmpty)
              Text(
                'Keine WLAN-Adresse gefunden. Ist das Gerät mit dem Heimnetz verbunden?',
                style: theme.textTheme.bodySmall,
              ),
            for (final url in urls)
              _CopyRow(label: 'Adresse', value: url),
            if (urls.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Mit dem Handy öffnen'),
                      content: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _QrBox(data: controller.webQuickLoginUrl(urls.first) ?? urls.first),
                          const SizedBox(height: 12),
                          Text(
                            'Mit der Handykamera scannen – du bist direkt angemeldet '
                            '(Code gilt einmal, 10 Minuten). Sonst Adresse öffnen und '
                            'PIN ${controller.webPin ?? ''} eingeben.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                      actions: [
                        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Fertig')),
                      ],
                    ),
                  ),
                  icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                  label: const Text('Als QR-Code zeigen'),
                ),
              ),
            _CopyRow(
              label: 'PIN',
              value: controller.webPin ?? '',
              big: true,
              trailing: IconButton(
                tooltip: 'Neue PIN (meldet alle Browser ab)',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: controller.regenerateWebPin,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Adresse im Browser eines anderen Geräts im selben WLAN eingeben und PIN '
              'eintippen. Die Verbindung ist unverschlüsselt (http) – nur im eigenen '
              'Heimnetz verwenden.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _CopyRow extends StatelessWidget {
  const _CopyRow({required this.label, required this.value, this.big = false, this.trailing});
  final String label;
  final String value;
  final bool big;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(label, style: theme.textTheme.labelSmall),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: (big ? theme.textTheme.titleLarge : theme.textTheme.bodyLarge)?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
                letterSpacing: big ? 4 : null,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            tooltip: '$label kopieren',
            icon: const Icon(Icons.copy_rounded, size: 20),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: value));
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(content: Text('$label kopiert')));
              }
            },
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// QR code on a white tile (scans reliably in dark mode too).
class _QrBox extends StatelessWidget {
  const _QrBox({required this.data});
  final String data;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: SizedBox.square(
        dimension: 220,
        child: QrImageView(
          data: data,
          size: 220,
          padding: EdgeInsets.zero,
          backgroundColor: Colors.white,
          errorCorrectionLevel: QrErrorCorrectLevel.M,
          eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
          dataModuleStyle: const QrDataModuleStyle(
            dataModuleShape: QrDataModuleShape.square,
            color: Colors.black,
          ),
        ),
      ),
    );
  }
}
