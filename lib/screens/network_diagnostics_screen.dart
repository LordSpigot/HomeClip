import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_controller.dart';

class NetworkDiagnosticsScreen extends StatefulWidget {
  const NetworkDiagnosticsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<NetworkDiagnosticsScreen> createState() => _NetworkDiagnosticsScreenState();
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

  Future<void> _doConnect() async {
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

  Future<void> _doRetry() async {
    setState(() => _busy = true);
    try {
      // Restart starts the native NWBrowser exactly once. Do not cancel a
      // pending iOS permission prompt by starting a second browser immediately.
      await widget.controller.retryDiscovery();
      await Future<void>.delayed(const Duration(milliseconds: 900));
      await widget.controller.refreshLocalNetworkDiagnostic();
      if (mounted) setState(() => _result = 'Netzwerksuche neu gestartet');
    } catch (e) {
      if (mounted) setState(() => _result = 'Neustart fehlgeschlagen: $e');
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
            Text('Eigene LAN-Adressen (für die Gegenstelle):',
                style: Theme.of(context).textTheme.titleSmall),
            if (controller.localEndpoints.isEmpty)
              const Text('Keine private IPv4-Adresse verfügbar. WLAN/Netzwerk prüfen.')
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
            const SizedBox(height: 8),
            Text(controller.discoveryDiagnostic),
            const SizedBox(height: 8),
            Text('iOS-Berechtigung: ${controller.iosNetworkDiagnostic}'),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: _busy ? null : _doRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('LAN-Berechtigung prüfen & Suche neu starten'),
            ),
            const Divider(height: 35),
            Text('Direktverbindung ohne Bonjour',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text(
              'Trage die oben angezeigte LAN-Adresse des anderen Geräts ein. '
              'Die Verbindung ist weiterhin verschlüsselt und funktioniert nur mit gleichem HomeClip-Schlüssel.',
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
              onSubmitted: (_) { if (!_busy) _doConnect(); },
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : _doConnect,
              icon: const Icon(Icons.cable_rounded),
              label: Text(_busy ? 'Prüfe Verbindung …' : 'Direkt verbinden'),
            ),
            if (_result != null) ...[
              const SizedBox(height: 16),
              SelectableText(_result!),
            ],
            const SizedBox(height: 18),
            const Text(
              'Wenn der Verbindungsversuch scheitert: Windows-Firewall für das private '
              'Netzwerk prüfen und am iPhone den lokalen Netzwerkzugriff erlauben. '
              'Im Gast-WLAN oder bei aktivierter Client-Isolation funktioniert P2P nicht.',
            ),
            const SizedBox(height: 12),
            Text('Raum: ${controller.settings?.roomHash ?? ''}',
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
    },
  );
}
