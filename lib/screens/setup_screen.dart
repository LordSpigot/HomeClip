import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_controller.dart';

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
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.content_paste_go_rounded, size: 72),
                  const SizedBox(height: 18),
                  Text(
                    'HomeClip',
                    style: Theme.of(context).textTheme.displaySmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Deine manuell befüllte P2P-Ablage im Heimnetz – ohne zentralen Server.',
                    style: Theme.of(context).textTheme.bodyLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.devices_rounded),
                      title: const Text('Dieses Gerät'),
                      subtitle: Text(widget.controller.detectedDeviceName),
                      trailing: const Icon(Icons.auto_awesome_rounded),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _keyController,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'Netzwerkschlüssel',
                      hintText: 'Auf allen Geräten identisch',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: 'Aus Zwischenablage',
                        icon: const Icon(Icons.content_paste_rounded),
                        onPressed: () async {
                          final data =
                              await Clipboard.getData(Clipboard.kTextPlain);
                          if (data?.text != null) {
                            _keyController.text = data!.text!.trim();
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Der Schlüssel verschlüsselt die Übertragung. Verwende denselben Schlüssel auf jedem Gerät.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final key = widget.controller.settingsService
                          .generateNetworkKey();
                      setState(() => _keyController.text = key);
                      await Clipboard.setData(ClipboardData(text: key));
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Neuer Schlüssel erzeugt und kopiert'),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.key_rounded),
                    label: const Text('Sicheren Schlüssel erzeugen'),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _busy ? null : _continue,
                    icon: const Icon(Icons.wifi_tethering_rounded),
                    label: Text(_busy ? 'Starte …' : 'Netzwerk verwenden'),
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bitte mindestens 12 Zeichen verwenden.')),
      );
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
