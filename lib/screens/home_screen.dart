import 'package:flutter/material.dart';

import '../models/clip_item.dart';
import '../services/app_controller.dart';
import '../widgets/clip_card.dart';
import 'settings_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('HomeClip'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Chip(
              avatar: const Icon(Icons.wifi_rounded, size: 18),
              label: Text('${controller.peerCount}'),
            ),
          ),
          IconButton(
            tooltip: 'Jetzt synchronisieren',
            onPressed: () => controller.p2p?.syncNow(),
            icon: const Icon(Icons.sync_rounded),
          ),
          IconButton(
            tooltip: 'Einstellungen',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => SettingsScreen(controller: controller)),
            ),
            icon: const Icon(Icons.settings_rounded),
          ),
        ],
      ),
      body: controller.items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.inventory_2_outlined, size: 64),
                    const SizedBox(height: 16),
                    Text('Noch nichts hier', style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 8),
                    const Text('Füge bewusst Text, Bilder, Videos oder Dateien hinzu. Nichts wird automatisch aus deiner Zwischenablage überwacht.', textAlign: TextAlign.center),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: () async => controller.p2p?.syncNow(),
              child: ListView.builder(
                padding: const EdgeInsets.only(top: 6, bottom: 100),
                itemCount: controller.items.length,
                itemBuilder: (_, i) => ClipCard(item: controller.items[i], controller: controller),
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAdd(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Hinzufügen'),
      ),
    );
  }

  Future<void> _showAdd(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.content_paste_rounded),
                title: const Text('Text aus Zwischenablage'),
                subtitle: const Text('Nur jetzt lesen und hinzufügen'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final ok = await controller.pasteClipboard();
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kein Text in der Zwischenablage')));
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.edit_note_rounded),
                title: const Text('Text eingeben'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _textDialog(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.image_rounded),
                title: const Text('Bild auswählen'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await _guard(context, () => controller.pickAndAdd(ClipKind.image));
                },
              ),
              ListTile(
                leading: const Icon(Icons.movie_rounded),
                title: const Text('Video auswählen'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await _guard(context, () => controller.pickAndAdd(ClipKind.video));
                },
              ),
              ListTile(
                leading: const Icon(Icons.attach_file_rounded),
                title: const Text('Datei auswählen'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await _guard(context, () => controller.pickAndAdd(ClipKind.file));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _textDialog(BuildContext context) async {
    final input = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Text hinzufügen'),
        content: TextField(
          controller: input,
          autofocus: true,
          minLines: 3,
          maxLines: 12,
          decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Text …'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Abbrechen')),
          FilledButton(
            onPressed: () async {
              await controller.addText(input.text);
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: const Text('Hinzufügen'),
          ),
        ],
      ),
    );
  }

  Future<void> _guard(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }
}
