import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_surface.dart';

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

  Future<void> _repair() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _result = 'Verbinde lokale Netzwerkdienste neu …';
    });
    try {
      final result = await widget.controller.repairNetworking();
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
          final theme = Theme.of(context);
          final palette = HomeClipPalette.of(context);
          return GlassBackdrop(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                title: const Text('Netzwerkdiagnose'),
                flexibleSpace: const GlassBarBackground(),
              ),
              body: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                    children: [
                      const SectionLabel('Dieses Gerät'),
                      GlassSurface(
                        padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(controller.settings?.deviceName ?? '-', style: theme.textTheme.titleMedium),
                            const SizedBox(height: 4),
                            Text('Eigene LAN-Adresse', style: theme.textTheme.labelSmall),
                            if (controller.localEndpoints.isEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 6, right: 8),
                                child: Text(
                                  controller.networkStarting
                                      ? 'Netzwerk wird gestartet …'
                                      : 'Keine private IPv4-Adresse ermittelt. DNS-SD kann trotzdem über den Hostnamen funktionieren.',
                                  style: theme.textTheme.bodySmall,
                                ),
                              )
                            else
                              for (final endpoint in controller.localEndpoints)
                                Row(
                                  children: [
                                    Expanded(
                                      child: SelectableText(
                                        endpoint,
                                        style: theme.textTheme.bodyLarge?.copyWith(
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.copy_rounded, size: 20),
                                      tooltip: 'Adresse kopieren',
                                      onPressed: () => Clipboard.setData(ClipboardData(text: endpoint)),
                                    ),
                                  ],
                                ),
                          ],
                        ),
                      ),
                      const SectionLabel('Status'),
                      GlassSurface(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: 10,
                                  color: controller.peerCount > 0 ? palette.online : palette.warning,
                                ),
                                const SizedBox(width: 8),
                                Expanded(child: Text(controller.networkStatus, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurface))),
                              ],
                            ),
                            if (controller.lastError != null) ...[
                              const SizedBox(height: 8),
                              SelectableText(
                                'Startfehler: ${controller.lastError}',
                                style: TextStyle(color: theme.colorScheme.error),
                              ),
                            ],
                            const SizedBox(height: 8),
                            SelectableText(controller.discoveryDiagnostic, style: theme.textTheme.bodySmall),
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
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: _busy ? null : _repair,
                              icon: const Icon(Icons.healing_rounded),
                              label: const Text('Verbindung reparieren'),
                            ),
                            if (Platform.isIOS) ...[
                              const SizedBox(height: 10),
                              Text(
                                'HomeClip verwendet auf iPhone/iPad ausschließlich Apples native '
                                'Bonjour/DNS-SD-Schnittstelle für die Geräteerkennung. Es gibt '
                                'keinen eigenen UDP-Broadcast und keinen IP-Massenscan.',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SectionLabel('Direktverbindung'),
                      GlassSurface(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Fallback: Trage die LAN-Adresse des anderen Geräts direkt ein. '
                              'Beide Geräte müssen denselben HomeClip-Schlüssel verwenden.',
                              style: theme.textTheme.bodySmall,
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _address,
                              keyboardType: TextInputType.url,
                              autocorrect: false,
                              decoration: const InputDecoration(
                                labelText: 'IP-Adresse:Port',
                                hintText: '192.168.178.20:45873',
                                prefixIcon: Icon(Icons.lan_rounded),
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
                          ],
                        ),
                      ),
                      if (_result != null) ...[
                        const SectionLabel('Ergebnis'),
                        GlassSurface(
                          padding: const EdgeInsets.all(16),
                          child: SelectableText(_result!),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Text(
                        'HomeClip ist masterlos: DNS-SD findet gleichberechtigte Peers, '
                        'TCP 45873 übernimmt den verschlüsselten Merge-Sync. Unter Windows '
                        'sollte dein Heim-WLAN als privates Netzwerk eingestuft sein.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Raum: ${controller.settings?.roomHash ?? ''}',
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
}
