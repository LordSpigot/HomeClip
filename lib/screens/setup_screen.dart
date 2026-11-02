import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../pairing/join_link.dart';
import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_surface.dart';
import '../widgets/homeclip_logo.dart';
import 'qr_scan_screen.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _keyController = TextEditingController();
  bool _busy = false;
  bool _obscure = true;

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    return GlassBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 28, 22, 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(30),
                          boxShadow: [
                            BoxShadow(
                              color: AppTheme.brandViolet.withValues(alpha: .40),
                              blurRadius: 48,
                              offset: const Offset(0, 14),
                            ),
                          ],
                        ),
                        child: const HomeClipLogo(size: 104),
                      ),
                    ),
                    const SizedBox(height: 26),
                    Text(
                      'Willkommen bei HomeClip',
                      style: theme.textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Deine private Ablage für Texte, Fotos, Videos und Dateien – '
                      'direkt zwischen deinen Geräten im Heimnetz.',
                      style: theme.textTheme.bodyLarge?.copyWith(color: palette.muted),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    const _Feature(
                      icon: Icons.lock_rounded,
                      title: 'Verschlüsselt',
                      text: 'Die Übertragung wird mit deinem Netzwerkschlüssel verschlüsselt.',
                    ),
                    const _Feature(
                      icon: Icons.hub_rounded,
                      title: 'Ohne Server & Cloud',
                      text: 'Gleichberechtigte Geräte synchronisieren direkt im WLAN.',
                    ),
                    const _Feature(
                      icon: Icons.back_hand_rounded,
                      title: 'Nur was du teilst',
                      text: 'Keine Zwischenablage-Überwachung – du entscheidest.',
                    ),
                    const SizedBox(height: 18),
                    GlassSurface(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.smartphone_rounded, size: 20, color: theme.colorScheme.primary),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  widget.controller.detectedDeviceName,
                                  style: theme.textTheme.titleMedium,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text('automatisch erkannt', style: theme.textTheme.labelSmall),
                            ],
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _keyController,
                            autocorrect: false,
                            enableSuggestions: false,
                            obscureText: _obscure,
                            onSubmitted: (_) => _continue(),
                            decoration: InputDecoration(
                              labelText: 'Netzwerkschlüssel',
                              hintText: 'Auf allen Geräten identisch',
                              prefixIcon: const Icon(Icons.key_rounded),
                              suffixIcon: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: _obscure ? 'Anzeigen' : 'Verbergen',
                                    icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                                    onPressed: () => setState(() => _obscure = !_obscure),
                                  ),
                                  IconButton(
                                    tooltip: 'Aus Zwischenablage einfügen',
                                    icon: const Icon(Icons.content_paste_rounded),
                                    onPressed: _paste,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Mindestens 12 Zeichen. Schon ein Gerät eingerichtet? Dort unter '
                            'Einstellungen → „Neues Gerät hinzufügen“ den QR-Code zeigen. '
                            'Neu hier? Erzeuge einen Schlüssel.',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 14),
                          if (Platform.isAndroid || Platform.isIOS) ...[
                            FilledButton.tonalIcon(
                              onPressed: _busy ? null : _scan,
                              icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
                              label: const Text('QR-Code eines Geräts scannen'),
                            ),
                            const SizedBox(height: 10),
                          ],
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _generate,
                            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                            label: const Text('Sicheren Schlüssel erzeugen'),
                          ),
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed: _busy ? null : _continue,
                            icon: _busy
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.arrow_forward_rounded),
                            label: Text(_busy ? 'Starte …' : 'Los geht’s'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text != null && text.isNotEmpty) {
      setState(() => _keyController.text = JoinLink.parseKey(text) ?? text);
    }
  }

  Future<void> _scan() async {
    final key = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScanScreen()),
    );
    if (key == null || !mounted) return;
    setState(() => _keyController.text = key);
    await _continue();
  }

  Future<void> _generate() async {
    final key = widget.controller.settingsService.generateNetworkKey();
    setState(() {
      _keyController.text = key;
      _obscure = false;
    });
    await Clipboard.setData(ClipboardData(text: key));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Neuer Schlüssel erzeugt und kopiert')),
      );
    }
  }

  Future<void> _continue() async {
    if (_busy) return;
    final key = JoinLink.parseKey(_keyController.text) ?? '';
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

class _Feature extends StatelessWidget {
  const _Feature({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: theme.colorScheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurface)),
                Text(text, style: theme.textTheme.bodySmall?.copyWith(color: palette.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
