import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_controller.dart';
import '../services/p2p_service.dart';
import '../theme/app_theme.dart';
import '../version.dart';
import '../widgets/ui.dart';
import 'network_diagnostics_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) => _build(context),
      );

  void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _build(BuildContext context) {
    final settings = controller.settings!;
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    final peers = controller.peerCount;

    return Scaffold(
      appBar: AppBar(scrolledUnderElevation: 0, title: const Text('Einstellungen')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          ContentWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Dieses Gerät'),
                Panel(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.devices_rounded),
                        title: Text(settings.deviceName),
                        subtitle: const Text('Name wird automatisch erkannt'),
                        trailing: IconButton(
                          tooltip: 'Neu erkennen',
                          icon: const Icon(Icons.refresh_rounded),
                          onPressed: () async {
                            await controller.redetectDeviceName();
                            if (context.mounted) _toast(context, 'Gerätename aktualisiert');
                          },
                        ),
                      ),
                      const Divider(indent: 16, endIndent: 16),
                      ListTile(
                        leading: const Icon(Icons.key_rounded),
                        title: const Text('Netzwerkschlüssel'),
                        subtitle: Text('Raum ${settings.roomHash}'),
                        trailing: IconButton(
                          tooltip: 'Schlüssel kopieren',
                          icon: const Icon(Icons.copy_rounded),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: settings.networkKey),
                            );
                            if (context.mounted) _toast(context, 'Schlüssel kopiert');
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SectionTitle('Netzwerk'),
                Panel(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: StatusDot(
                      color: peers > 0 ? palette.online : palette.warning,
                      size: 10,
                    ),
                    title: Text(
                      peers == 0
                          ? 'Kein anderes Gerät online'
                          : (peers == 1 ? '1 Gerät online' : '$peers Geräte online'),
                    ),
                    subtitle: Text(controller.networkStatus),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            NetworkDiagnosticsScreen(controller: controller),
                      ),
                    ),
                  ),
                ),
                if (controller.lastError != null) ...[
                  const SizedBox(height: 8),
                  Panel(
                    accent: theme.colorScheme.error,
                    child: Text(
                      controller.lastError!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                ],
                const SectionTitle('Darstellung'),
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
                      icon: Icon(Icons.light_mode_outlined),
                      label: Text('Hell'),
                    ),
                    ButtonSegment(
                      value: 'dark',
                      icon: Icon(Icons.dark_mode_outlined),
                      label: Text('OLED'),
                    ),
                  ],
                  selected: {settings.themeMode},
                  onSelectionChanged: (s) => controller.setTheme(s.first),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'Dunkel nutzt echtes Schwarz – auf OLED-Displays bleiben '
                    'diese Pixel aus.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                const SectionTitle('Dateien automatisch laden'),
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 10 * 1024 * 1024, label: Text('bis 10 MB')),
                    ButtonSegment(value: 50 * 1024 * 1024, label: Text('bis 50 MB')),
                    ButtonSegment(value: 200 * 1024 * 1024, label: Text('bis 200 MB')),
                  ],
                  selected: {settings.autoDownloadBytes},
                  onSelectionChanged: (s) => controller.setAutoDownloadBytes(s.first),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'Kleinere Dateien kommen automatisch auf dieses Gerät. '
                    'Größere erscheinen sofort in der Liste und werden mit '
                    '„Laden“ übertragen.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                const SectionTitle('Über HomeClip'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'Version $appVersion, Protokoll v${P2PService.protocolVersion}. '
                    'Ohne Server und ohne Master: Jedes Gerät hält seinen eigenen '
                    'Stand, die jeweils neuere Änderung gewinnt. Gelöschtes bleibt '
                    'gelöscht, auch wenn ein altes Gerät später wieder online kommt.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
