import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_controller.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _name;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.controller.settings?.deviceName ?? '');
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.controller.settings!;
    return Scaffold(
      appBar: AppBar(title: const Text('Einstellungen')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Gerätename', border: OutlineInputBorder()),
            onSubmitted: widget.controller.updateDeviceName,
          ),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Netzwerkschlüssel'),
            subtitle: Text('••••••••••••  · Raum ${settings.roomHash}'),
            trailing: IconButton(
              tooltip: 'Schlüssel kopieren',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: settings.networkKey));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Schlüssel kopiert')));
                }
              },
              icon: const Icon(Icons.copy_rounded),
            ),
          ),
          const Divider(),
          DropdownButtonFormField<String>(
            value: settings.themeMode,
            decoration: const InputDecoration(labelText: 'Darstellung'),
            items: const [
              DropdownMenuItem(value: 'system', child: Text('System')), 
              DropdownMenuItem(value: 'light', child: Text('Hell')),
              DropdownMenuItem(value: 'dark', child: Text('Dunkel')),
            ],
            onChanged: (value) {
              if (value != null) widget.controller.setTheme(value);
            },
          ),
          const SizedBox(height: 22),
          Text('Automatischer Dateisync', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text('Dateien bis zur gewählten Größe werden automatisch repliziert. Größere Videos/Dateien erscheinen sofort als Metadaten und werden erst mit „Laden“ übertragen.'),
          const SizedBox(height: 10),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 10 * 1024 * 1024, label: Text('10 MB')),
              ButtonSegment(value: 50 * 1024 * 1024, label: Text('50 MB')),
              ButtonSegment(value: 200 * 1024 * 1024, label: Text('200 MB')),
            ],
            selected: {settings.autoDownloadBytes},
            onSelectionChanged: (s) => widget.controller.setAutoDownloadBytes(s.first),
          ),
          const SizedBox(height: 22),
          Card(
            child: ListTile(
              leading: const Icon(Icons.devices_rounded),
              title: Text('${widget.controller.peerCount} Gerät(e) online'),
              subtitle: const Text('Peers werden im gleichen LAN automatisch über mDNS/Bonjour gefunden.'),
            ),
          ),
        ],
      ),
    );
  }
}
