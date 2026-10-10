import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_controller.dart';
import 'network_diagnostics_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final settings = controller.settings!;
    return Scaffold(
      appBar: AppBar(title: const Text('Einstellungen')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.devices_rounded),
              title: const Text('Gerätename'),
              subtitle: Text('${settings.deviceName}\nAutomatisch erkannt'),
              isThreeLine: true,
              trailing: IconButton(
                tooltip: 'Neu erkennen',
                onPressed: () async {
                  await controller.redetectDeviceName();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Gerätename neu erkannt')),
                    );
                  }
                },
                icon: const Icon(Icons.refresh_rounded),
              ),
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Netzwerkschlüssel'),
            subtitle: Text('••••••••••••  · Raum ${settings.roomHash}'),
            trailing: IconButton(
              tooltip: 'Schlüssel kopieren',
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: settings.networkKey),
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Schlüssel kopiert')),
                  );
                }
              },
              icon: const Icon(Icons.copy_rounded),
            ),
          ),
          const Divider(),
          DropdownButtonFormField<String>(
            initialValue: settings.themeMode,
            decoration: const InputDecoration(labelText: 'Darstellung'),
            items: const [
              DropdownMenuItem(value: 'system', child: Text('System')),
              DropdownMenuItem(value: 'light', child: Text('Hell')),
              DropdownMenuItem(value: 'dark', child: Text('Dunkel')),
            ],
            onChanged: (value) {
              if (value != null) controller.setTheme(value);
            },
          ),
          const SizedBox(height: 22),
          Text(
            'Automatischer Dateisync',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'Dateien bis zur gewählten Größe werden automatisch repliziert. Größere Videos/Dateien erscheinen sofort als Metadaten und werden erst mit „Laden“ übertragen.',
          ),
          const SizedBox(height: 10),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 10 * 1024 * 1024, label: Text('10 MB')),
              ButtonSegment(value: 50 * 1024 * 1024, label: Text('50 MB')),
              ButtonSegment(value: 200 * 1024 * 1024, label: Text('200 MB')),
            ],
            selected: {settings.autoDownloadBytes},
            onSelectionChanged: (s) =>
                controller.setAutoDownloadBytes(s.first),
          ),
          const SizedBox(height: 22),
          Card(
            child: ListTile(
              leading: const Icon(Icons.wifi_tethering_rounded),
              title: Text('${controller.peerCount} Gerät(e) online'),
              subtitle: Text(
                '${controller.networkStatus}\n'
                'Peers werden im gleichen LAN automatisch über Bonjour/mDNS gefunden.',
              ),
              isThreeLine: true,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              leading: const Icon(Icons.cable_rounded),
              title: const Text('Netzwerkdiagnose & direkte Verbindung'),
              subtitle: const Text('IP-Adressen, Bonjour-Fehler und iOS-Berechtigung prüfen'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => NetworkDiagnosticsScreen(controller: controller),
              )),
            ),
          ),
          if (controller.lastError != null) ...[
            const SizedBox(height: 10),
            Card(
              child: ListTile(
                leading: const Icon(Icons.error_outline_rounded),
                title: const Text('Netzwerkfehler'),
                subtitle: Text(controller.lastError!),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            'Auf iPhone/iPad fragt HomeClip beim Start des P2P-Netzwerks ausdrücklich nach dem Zugriff auf das lokale Netzwerk. Die Berechtigung kann danach unter „Datenschutz & Sicherheit → Lokales Netzwerk“ geändert werden.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
