import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_controller.dart';
import '../services/export_service.dart';
import '../theme/app_theme.dart';
import '../version.dart';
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
                        subtitle: Text('•••••••••••• · Raum ${settings.roomHash}'),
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
                    ],
                  ),
                ),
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
            child: Text(keys, style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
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
