import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/clip_item.dart';
import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/ui.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _keyController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      for (final kind in ClipKind.values)
                        Container(
                          width: 28,
                          height: 5,
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: palette.kind(kind),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Text(
                    'HomeClip',
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Deine Ablage für Text, Bilder, Videos und Dateien – direkt '
                    'zwischen deinen Geräten im Heimnetz, ohne Server.',
                    style: theme.textTheme.bodyLarge?.copyWith(color: palette.muted),
                  ),
                  const SizedBox(height: 28),
                  Panel(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      leading: const Icon(Icons.devices_rounded),
                      title: Text(widget.controller.detectedDeviceName),
                      subtitle: const Text('Dieses Gerät, automatisch erkannt'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _keyController,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: fieldDecoration(
                      context,
                      label: 'Netzwerkschlüssel',
                      hint: 'Auf allen Geräten identisch',
                      suffixIcon: IconButton(
                        tooltip: 'Aus Zwischenablage einfügen',
                        icon: const Icon(Icons.content_paste_rounded),
                        onPressed: () async {
                          final data = await Clipboard.getData(Clipboard.kTextPlain);
                          final text = data?.text?.trim();
                          if (text != null && text.isNotEmpty) {
                            _keyController.text = text;
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Der Schlüssel verschlüsselt jede Übertragung. Erzeuge ihn auf '
                    'dem ersten Gerät und füge ihn auf allen weiteren ein.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final key = widget.controller.settingsService.generateNetworkKey();
                      setState(() => _keyController.text = key);
                      await Clipboard.setData(ClipboardData(text: key));
                      if (mounted) _toast('Neuer Schlüssel erzeugt und kopiert');
                    },
                    icon: const Icon(Icons.key_rounded),
                    label: const Text('Neuen Schlüssel erzeugen'),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _busy ? null : _continue,
                    icon: const Icon(Icons.wifi_tethering_rounded),
                    label: Text(_busy ? 'Starte …' : 'Mit diesem Schlüssel starten'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _continue() async {
    final key = _keyController.text.trim();
    if (key.length < 12) {
      _toast('Der Schlüssel braucht mindestens 12 Zeichen.');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.controller.configureNetwork(key: key);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
