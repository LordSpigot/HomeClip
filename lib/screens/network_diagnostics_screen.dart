import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_controller.dart';

class NetworkDiagnosticsScreen extends StatefulWidget {
  const NetworkDiagnosticsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<NetworkDiagnosticsScreen> createState() =>
      _NetworkDiagnosticsScreenState();
}

class _NetworkDiagnosticsScreenState extends State<NetworkDiagnosticsScreen> {
  final _address = TextEditingController();
  bool _busy = false;
  String? _result;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _result = Platform.isIOS
          ? 'Sende HomeClip-Discovery … Falls iOS fragt, bitte „Erlauben“ wählen.'
          : 'Sende HomeClip-Discovery …';
    });
    try {
      final result = await widget.controller.scanLocalNetwork();
      if (mounted) setState(() => _result = result);
    } catch (e) {
      if (mounted) setState(() => _result = 'Fehler: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _doConnect() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await widget.controller.connectManual(_address.text);
      if (mounted) setState(() => _result = result);
    } catch (e) {
      if (mounted) setState(() => _result = 'Fehler: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final controller = widget.controller;
          return Scaffold(
            appBar: AppBar(title: const Text('Netzwerkdiagnose')),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Dieses Gerät',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(controller.settings?.deviceName ?? '-'),
                const SizedBox(height: 12),
                Text(
                  'Eigene LAN-Adresse:',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                if (controller.localEndpoints.isEmpty)
                  Text(
                    controller.networkStarting
                        ? 'Netzwerk wird gestartet …'
                        : 'Keine private IPv4-Adresse verfügbar. WLAN/LAN prüfen.',
                  )
                else
                  for (final endpoint in controller.localEndpoints)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: SelectableText(endpoint),
                      trailing: IconButton(
                        icon: const Icon(Icons.copy),
                        tooltip: 'Adresse kopieren',
                        onPressed: () => Clipboard.setData(
                          ClipboardData(text: endpoint),
                        ),
                      ),
                    ),
                const Divider(height: 30),
                Text('Verbindungsstatus: ${controller.networkStatus}'),
                if (controller.lastError != null) ...[
                  const SizedBox(height: 8),
                  SelectableText(
                    'Startfehler: ${controller.lastError}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(controller.discoveryDiagnostic),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _busy ? null : _scan,
                  icon: controller.scanning
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.radar_rounded),
                  label: Text(
                    Platform.isIOS
                        ? 'Lokales Netzwerk prüfen & Geräte suchen'
                        : 'HomeClip-Geräte suchen',
                  ),
                ),
                if (Platform.isIOS) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'iOS zeigt die Freigabe für „Lokales Netzwerk“ erst an, '
                    'wenn HomeClip im Vordergrund wirklich auf dein LAN zugreift. '
                    'HomeClip sendet dafür nur wenige UDP-Broadcasts im Heimnetz. '
                    'Es werden keine 253 IP-Adressen mehr durchprobiert.',
                  ),
                ],
                const Divider(height: 35),
                Text(
                  'Direktverbindung',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Alternativ kannst du die oben angezeigte Adresse des anderen '
                  'Geräts direkt eintragen. Beide Geräte müssen denselben '
                  'HomeClip-Schlüssel verwenden.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _address,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'IP-Adresse:Port',
                    hintText: '192.168.178.20:45873',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) {
                    if (!_busy) _doConnect();
                  },
                ),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _doConnect,
                  icon: const Icon(Icons.cable_rounded),
                  label: const Text('Direkt verbinden'),
                ),
                if (_result != null) ...[
                  const SizedBox(height: 16),
                  SelectableText(_result!),
                ],
                const SizedBox(height: 18),
                const Text(
                  'HomeClip nutzt UDP 45872 nur zur Geräteerkennung und TCP 45873 '
                  'für den verschlüsselten Sync. Unter Windows sollte dein Heim-WLAN '
                  'als privates Netzwerk eingestuft sein. Gast-WLAN oder '
                  'Client-/AP-Isolation verhindert P2P.',
                ),
                const SizedBox(height: 12),
                Text(
                  'Raum: ${controller.settings?.roomHash ?? ''}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          );
        },
      );
}
