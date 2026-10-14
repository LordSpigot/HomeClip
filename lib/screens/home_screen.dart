import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/clip_item.dart';
import '../services/app_controller.dart';
import '../widgets/clip_card.dart';
import '../widgets/glass_surface.dart';
import 'settings_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          scrolledUnderElevation: 0,
          titleSpacing: 20,
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.layers_rounded, size: 25),
              const SizedBox(width: 9),
              Text('HomeClip', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -.6)),
            ],
          ),
          actions: [
            Tooltip(
              message: '${controller.peerCount} Geräte verbunden',
              child: Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: .10),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.circle, size: 8, color: controller.peerCount > 0 ? const Color(0xFF53C9A0) : theme.colorScheme.outline),
                      const SizedBox(width: 7),
                      Text('${controller.peerCount}', style: theme.textTheme.labelLarge),
                    ]),
                  ),
                ),
              ),
            ),
            IconButton(tooltip: 'Synchronisieren', onPressed: () => controller.p2p?.syncNow(), icon: const Icon(Icons.sync_rounded)),
            IconButton(tooltip: 'Einstellungen', onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsScreen(controller: controller))), icon: const Icon(Icons.tune_rounded)),
            const SizedBox(width: 7),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: GlassSurface(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                    child: Row(children: [
                      Icon(Icons.lock_outline_rounded, size: 17, color: theme.colorScheme.primary),
                      const SizedBox(width: 10),
                      Expanded(child: Text('Private Ablage  ·  ${controller.items.length} Einträge', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
                      Text('Neueste zuerst', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ]),
                  ),
                ),
                Expanded(
                  child: controller.items.isEmpty
                      ? const _EmptyState()
                      : RefreshIndicator(
                          onRefresh: () => controller.p2p?.syncNow() ?? Future<void>.value(),
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(14, 2, 14, 115),
                            itemCount: controller.items.length,
                            itemBuilder: (_, i) => Padding(
                              padding: const EdgeInsets.only(bottom: 7),
                              child: ClipCard(item: controller.items[i], controller: controller),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          tooltip: 'Neuen Eintrag hinzufügen',
          onPressed: () => _startAdd(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Hinzufügen'),
        ),
      ),
    );
  }

  Future<void> _startAdd(BuildContext context) async {
    // Clipboard access is strictly user-initiated, never observed in background.
    String? clipboardText;
    try {
      clipboardText = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on PlatformException {
      // iOS clipboard restrictions or a non-text clipboard: fall back to picker.
    }
    if (!context.mounted) return;
    final value = clipboardText?.trim();
    if (value == null || value.isEmpty) {
      await _showChoices(context);
      return;
    }
    final choice = await showModalBottomSheet<_AddChoice>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Zwischenablage gefunden', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 7),
            const Text('Soll dieser Text zu HomeClip hinzugefügt und mit deinen Geräten synchronisiert werden?'),
            const SizedBox(height: 14),
            GlassSurface(
              padding: const EdgeInsets.all(14),
              child: Text(value, maxLines: 4, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(height: 15),
            FilledButton.icon(
              onPressed: () => Navigator.pop(sheetContext, _AddChoice.clipboard),
              icon: const Icon(Icons.send_rounded, size: 18),
              label: const Text('Ja, zur Ablage hinzufügen'),
            ),
            TextButton.icon(
              onPressed: () => Navigator.pop(sheetContext, _AddChoice.other),
              icon: const Icon(Icons.add_circle_outline),
              label: const Text('Anderen Inhalt auswählen'),
            ),
            TextButton(onPressed: () => Navigator.pop(sheetContext), child: const Text('Abbrechen')),
          ]),
        ),
      ),
    );
    if (!context.mounted) return;
    if (choice == _AddChoice.clipboard) {
      try {
        await controller.addText(value);
        if (context.mounted) _feedback(context, 'Zur Ablage hinzugefügt');
      } catch (e) {
        if (context.mounted) _feedback(context, '$e');
      }
    } else if (choice == _AddChoice.other) {
      await _showChoices(context);
    }
  }

  Future<void> _showChoices(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(title: Text('Zur Ablage hinzufügen', style: Theme.of(context).textTheme.titleMedium)),
            ListTile(leading: const Icon(Icons.edit_note_rounded), title: const Text('Text schreiben'), onTap: () {
              Navigator.pop(sheetContext);
              _textDialog(context);
            }),
            ListTile(leading: const Icon(Icons.image_outlined), title: const Text('Foto auswählen'), onTap: () {
              Navigator.pop(sheetContext);
              _guard(context, () => controller.pickAndAdd(ClipKind.image));
            }),
            ListTile(leading: const Icon(Icons.movie_outlined), title: const Text('Video auswählen'), onTap: () {
              Navigator.pop(sheetContext);
              _guard(context, () => controller.pickAndAdd(ClipKind.video));
            }),
            ListTile(leading: const Icon(Icons.attach_file_rounded), title: const Text('Datei auswählen'), onTap: () {
              Navigator.pop(sheetContext);
              _guard(context, () => controller.pickAndAdd(ClipKind.file));
            }),
          ]),
        ),
      ),
    );
  }

  Future<void> _textDialog(BuildContext context) async {
    final input = TextEditingController();
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Text hinzufügen'),
          content: TextField(
            controller: input,
            autofocus: true,
            minLines: 3,
            maxLines: 10,
            decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Dein Text …'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Abbrechen')),
            FilledButton.icon(
              icon: const Icon(Icons.send_rounded, size: 18),
              onPressed: () async {
                final value = input.text.trim();
                if (value.isEmpty) return;
                try {
                  await controller.addText(value);
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                } catch (e) {
                  if (dialogContext.mounted) _feedback(dialogContext, '$e');
                }
              },
              label: const Text('Hinzufügen'),
            ),
          ],
        ),
      );
    } finally {
      input.dispose();
    }
  }

  Future<void> _guard(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (context.mounted) _feedback(context, '$e');
    }
  }

  void _feedback(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}

enum _AddChoice { clipboard, other }

class _EmptyState extends StatelessWidget {
  const _EmptyState();
  @override
  Widget build(BuildContext context) {
    return Center(child: Padding(
      padding: const EdgeInsets.all(30),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.inbox_outlined, size: 52),
        const SizedBox(height: 14),
        Text('Deine Ablage ist leer', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const Text('Nur Inhalte, die du ausdrücklich hinzufügst, werden synchronisiert.', textAlign: TextAlign.center),
      ]),
    ));
  }
}
