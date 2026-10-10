import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/peer.dart';
import '../services/app_controller.dart';
import '../services/p2p_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';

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
  bool _resultIsError = false;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final message = await action();
      if (mounted) {
        setState(() {
          _result = message;
          _resultIsError = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _result = AppController.describeError(e);
          _resultIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) => _build(context),
      );

  Widget _build(BuildContext context) {
    final controller = widget.controller;
    final p2p = controller.p2p;
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    final hints = p2p?.hints ?? const <String>[];
    final peers = p2p?.knownPeers ?? const <PeerInfo>[];
    final targets = p2p?.targets ?? const <DiscoveryTargetView>[];

    return Scaffold(
      appBar: AppBar(scrolledUnderElevation: 0, title: const Text('Netzwerk')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          ContentWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                _statusHeader(context, controller),
                if (controller.lastError != null) ...[
                  const SizedBox(height: 10),
                  Panel(
                    accent: theme.colorScheme.error,
                    child: SelectableText(
                      controller.lastError!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                ],
                if (hints.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Panel(
                    accent: palette.warning,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final hint in hints)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(hint),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _run(controller.scanLocalNetwork),
                  icon: _busy
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: theme.colorScheme.onPrimary,
                          ),
                        )
                      : const Icon(Icons.radar_rounded),
                  label: const Text('Jetzt prüfen und abgleichen'),
                ),
                if (_result != null) ...[
                  const SizedBox(height: 10),
                  Panel(
                    accent: _resultIsError ? theme.colorScheme.error : palette.online,
                    child: SelectableText(_result!),
                  ),
                ],
                const SectionTitle('Geräte'),
                if (peers.isEmpty)
                  Panel(
                    child: Text(
                      'Noch kein anderes Gerät verbunden. Auf allen Geräten muss '
                      'HomeClip geöffnet sein und derselbe Schlüssel verwendet werden.',
                      style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
                    ),
                  )
                else
                  Panel(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < peers.length; i++) ...[
                          if (i > 0) const Divider(indent: 16, endIndent: 16),
                          _peerTile(context, peers[i]),
                        ],
                      ],
                    ),
                  ),
                if (targets.isNotEmpty) ...[
                  const SectionTitle('Gefundene Dienste und Direktziele'),
                  Panel(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < targets.length; i++) ...[
                          if (i > 0) const Divider(indent: 16, endIndent: 16),
                          _targetTile(context, targets[i]),
                        ],
                      ],
                    ),
                  ),
                ],
                const SectionTitle('Dieses Gerät'),
                Panel(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      _row(context, 'Name', controller.settings?.deviceName ?? '–'),
                      _row(
                        context,
                        'TCP-Server',
                        p2p == null
                            ? 'nicht gestartet'
                            : (p2p.serverListening
                                ? 'lauscht auf Port ${p2p.localPort}'
                                : 'geschlossen'),
                        ok: p2p?.serverListening,
                      ),
                      _row(
                        context,
                        'DNS-SD veröffentlicht',
                        p2p == null
                            ? '–'
                            : (p2p.registrationActive
                                ? 'ja'
                                : (p2p.registrationError ?? 'nein')),
                        ok: p2p?.registrationActive,
                      ),
                      _row(
                        context,
                        'DNS-SD-Suche',
                        p2p == null
                            ? '–'
                            : (p2p.discoveryActive
                                ? 'aktiv'
                                : (p2p.discoveryError ?? 'inaktiv')),
                        ok: p2p?.discoveryActive,
                      ),
                      _row(
                        context,
                        'Letzter Abgleich',
                        relativeTime(p2p?.lastSyncAt),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (controller.localEndpoints.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      controller.networkStarting
                          ? 'Netzwerk wird gestartet …'
                          : 'Keine private IPv4-Adresse gefunden. Ist das Gerät im WLAN?',
                      style: theme.textTheme.bodySmall,
                    ),
                  )
                else
                  Panel(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final endpoint in controller.localEndpoints)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.lan_outlined),
                            title: SelectableText(endpoint),
                            trailing: IconButton(
                              tooltip: 'Adresse kopieren',
                              icon: const Icon(Icons.copy_rounded, size: 20),
                              onPressed: () => Clipboard.setData(
                                ClipboardData(text: endpoint),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SectionTitle('Direkt verbinden'),
                Text(
                  'Falls ein Gerät nicht automatisch gefunden wird: dessen Adresse '
                  'aus „Dieses Gerät“ hier eintragen. HomeClip merkt sie sich und '
                  'versucht es künftig selbst.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _address,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: fieldDecoration(
                    context,
                    label: 'IP-Adresse oder IP:Port',
                    hint: '192.168.178.20:45873',
                  ),
                  onSubmitted: (_) =>
                      _run(() => controller.connectManual(_address.text)),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run(() => controller.connectManual(_address.text)),
                  icon: const Icon(Icons.cable_rounded),
                  label: const Text('Verbinden'),
                ),
                const SectionTitle('Statistik'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: SelectableText(
                    '${controller.discoveryDiagnostic}\n'
                    'Raum ${controller.settings?.roomHash ?? ''} · '
                    'Dienst ${P2PService.serviceType}',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                if (p2p?.lastInboundError != null) ...[
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      'Letzter Fehler eingehend: ${p2p!.lastInboundError}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
                if (Platform.isWindows) ...[
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      'Windows: Das WLAN muss als „Privates Netzwerk“ eingestuft '
                      'und HomeClip in der Firewall für private Netzwerke '
                      'zugelassen sein (TCP ${P2PService.fixedPort}).',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusHeader(BuildContext context, AppController controller) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    final online = controller.peerCount > 0;
    return Panel(
      accent: online ? palette.online : palette.warning,
      child: Row(
        children: [
          StatusDot(color: online ? palette.online : palette.warning, size: 12),
          const SizedBox(width: 14),
          Expanded(
            child: Text(controller.networkStatus, style: theme.textTheme.titleMedium),
          ),
          if (controller.syncing || controller.scanning)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }

  Widget _peerTile(BuildContext context, PeerInfo peer) {
    final palette = HomeClipPalette.of(context);
    final theme = Theme.of(context);
    final lines = <String>[
      peer.endpoint,
      'Zuletzt erreicht ${relativeTime(peer.lastContact)}',
      if (peer.oneWayOnly) 'Nur eingehend erreichbar',
      if (!peer.isOnline && peer.lastError != null) peer.lastError!,
    ];
    return ListTile(
      leading: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: StatusDot(
          color: peer.isOnline ? palette.online : palette.muted,
          size: 10,
        ),
      ),
      title: Text(peer.name),
      subtitle: Text(lines.join('\n'), style: theme.textTheme.bodySmall),
      isThreeLine: lines.length > 1,
    );
  }

  Widget _targetTile(BuildContext context, DiscoveryTargetView target) {
    final palette = HomeClipPalette.of(context);
    final theme = Theme.of(context);
    final state = target.connected
        ? 'verbunden mit ${target.deviceName ?? 'Gerät'}'
        : (target.error ?? (target.attempts == 0 ? 'wartet' : 'wird versucht'));
    return ListTile(
      dense: true,
      leading: Icon(
        target.manual ? Icons.cable_rounded : Icons.wifi_tethering_rounded,
        color: target.connected ? palette.online : palette.muted,
      ),
      title: Text(target.label),
      subtitle: Text(state, style: theme.textTheme.bodySmall),
    );
  }

  Widget _row(BuildContext context, String label, String value, {bool? ok}) {
    final palette = HomeClipPalette.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 128,
            child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted)),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (ok != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: StatusDot(color: ok ? palette.online : palette.warning),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(child: SelectableText(value)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
