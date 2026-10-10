import 'package:flutter/material.dart';

import '../models/clip_item.dart';
import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/clip_card.dart';
import '../widgets/ui.dart';
import 'settings_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final items = controller.items;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      appBar: AppBar(
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: const Text('HomeClip'),
        actions: [
          NetworkPill(controller: controller),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Jetzt abgleichen',
            onPressed: controller.p2p == null
                ? null
                : () => controller.p2p!.syncNow(),
            icon: const Icon(Icons.sync_rounded),
          ),
          IconButton(
            tooltip: 'Einstellungen',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsScreen(controller: controller),
              ),
            ),
            icon: const Icon(Icons.tune_rounded),
          ),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(color: HomeClipPalette.of(context).hairline),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async => controller.p2p?.syncNow(),
        child: items.isEmpty
            ? _EmptyState(controller: controller)
            : ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.only(top: 10, bottom: 96 + bottomInset),
                itemCount: items.length,
                itemBuilder: (_, i) => ContentWidth(
                  child: ClipCard(
                    key: ValueKey(items[i].id),
                    item: items[i],
                    controller: controller,
                  ),
                ),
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
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) => _AddSheet(
        onPaste: () async {
          Navigator.pop(sheetContext);
          final ok = await controller.pasteClipboard();
          if (!ok && context.mounted) {
            _toast(context, 'Die Zwischenablage enthält keinen Text.');
          }
        },
        onWrite: () {
          Navigator.pop(sheetContext);
          _textDialog(context);
        },
        onPick: (kind) async {
          Navigator.pop(sheetContext);
          await _guard(context, () => controller.pickAndAdd(kind));
        },
      ),
    );
  }

  Future<void> _textDialog(BuildContext context) async {
    final input = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Text hinzufügen'),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: input,
            autofocus: true,
            minLines: 4,
            maxLines: 12,
            decoration: fieldDecoration(dialogContext, hint: 'Text eingeben'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Abbrechen'),
          ),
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

  void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _guard(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (e) {
      if (context.mounted) _toast(context, AppController.describeError(e));
    }
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(32, 32, 32, 120),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        for (final kind in ClipKind.values)
                          Container(
                            width: 22,
                            height: 4,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: palette.kind(kind),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text('Die Ablage ist leer', style: theme.textTheme.headlineSmall),
                    const SizedBox(height: 10),
                    Text(
                      'Lege Text, Bilder, Videos oder Dateien bewusst hier ab. '
                      'Sie erscheinen auf allen deinen Geräten mit demselben '
                      'Schlüssel. Die Zwischenablage wird nie automatisch '
                      'mitgelesen.',
                      style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      controller.networkStatus,
                      style: theme.textTheme.bodySmall,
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
}

class _AddSheet extends StatelessWidget {
  const _AddSheet({
    required this.onPaste,
    required this.onWrite,
    required this.onPick,
  });

  final VoidCallback onPaste;
  final VoidCallback onWrite;
  final void Function(ClipKind kind) onPick;

  @override
  Widget build(BuildContext context) {
    final palette = HomeClipPalette.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: Text('Zur Ablage hinzufügen', style: theme.textTheme.titleLarge),
            ),
            FilledButton.icon(
              onPressed: onPaste,
              icon: const Icon(Icons.content_paste_rounded),
              label: const Text('Aus Zwischenablage einfügen'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _tile(context, Icons.edit_note_rounded, 'Text', palette.textKind, onWrite),
                const SizedBox(width: 8),
                _tile(context, Icons.image_outlined, 'Bild', palette.imageKind,
                    () => onPick(ClipKind.image)),
                const SizedBox(width: 8),
                _tile(context, Icons.movie_outlined, 'Video', palette.videoKind,
                    () => onPick(ClipKind.video)),
                const SizedBox(width: 8),
                _tile(context, Icons.insert_drive_file_outlined, 'Datei',
                    palette.fileKind, () => onPick(ClipKind.file)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    IconData icon,
    String label,
    Color color,
    VoidCallback onTap,
  ) {
    final palette = HomeClipPalette.of(context);
    return Expanded(
      child: Material(
        color: palette.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: palette.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              children: [
                Icon(icon, color: color),
                const SizedBox(height: 8),
                Text(label, style: Theme.of(context).textTheme.labelLarge),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
