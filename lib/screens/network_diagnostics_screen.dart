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
          ? 'Prüfe native DNS-SD/Bonjour-Suche … Falls iOS fragt, bitte „Erlauben“ wählen.'
          : 'Prüfe native DNS-SD-Suche …';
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
                Text('Dieses Gerät', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(controller.settings?.deviceName ?? '-'),
                const SizedBox(height: 12),
                Text('Eigene LAN-Adresse:', style: Theme.of(context).textTheme.titleSmall),
                if (controller.localEndpoints.isEmpty)
                  Text(
                    controller.networkStarting
                        ? 'Netzwerk wird gestartet …'
                        : 'Keine private IPv4-Adresse ermittelt. DNS-SD kann trotzdem über den Hostnamen funktionieren.',
                  )
                else
                  for (final endpoint in controller.localEndpoints)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: SelectableText(endpoint),
                      trailing: IconButton(
                        icon: const Icon(Icons.copy),
                        tooltip: 'Adresse kopieren',
                        onPressed: () => Clipboard.setData(ClipboardData(text: endpoint)),
                      ),
                    ),
                const Divider(height: 30),
                Text('Verbindungsstatus: ${controller.networkStatus}'),
                if (controller.lastError != null) ...[
                  const SizedBox(height: 8),
                  SelectableText(
                    'Startfehler: ${controller.lastError}',
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ],
                const SizedBox(height: 8),
                SelectableText(controller.discoveryDiagnostic),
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
                        ? 'Lokales Netzwerk & DNS-SD prüfen'
                        : 'HomeClip-Dienste prüfen',
                  ),
                ),
                if (Platform.isIOS) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'HomeClip verwendet auf iPhone/iPad ausschließlich Apples native '
                    'Bonjour/DNS-SD-Schnittstelle für die Geräteerkennung. Es gibt '
                    'keinen eigenen UDP-Broadcast und keinen IP-Massenscan.',
                  ),
                ],
                const Divider(height: 35),
                Text('Direktverbindung', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                const Text(
                  'Fallback: Trage die LAN-Adresse des anderen Geräts direkt ein. '
                  'Beide Geräte müssen denselben HomeClip-Schlüssel verwenden.',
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
                  'HomeClip ist masterlos: DNS-SD findet gleichberechtigte Peers, '
                  'TCP 45873 übernimmt den verschlüsselten Merge-Sync. Unter Windows '
                  'sollte dein Heim-WLAN als privates Netzwerk eingestuft sein.',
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
