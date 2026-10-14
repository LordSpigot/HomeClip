import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../models/clip_item.dart';
import '../services/app_controller.dart';
import '../services/export_service.dart';

class ClipCard extends StatelessWidget {
  const ClipCard({super.key, required this.item, required this.controller});

  final ClipItem item;
  final AppController controller;

  IconData get _typeIcon => switch (item.kind) {
        ClipKind.text => Icons.subject_rounded,
        ClipKind.image => Icons.image_rounded,
        ClipKind.video => Icons.movie_rounded,
        ClipKind.file => Icons.insert_drive_file_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final payload = controller.storage.payloadPath(item);
    final available = item.isText || (payload != null && File(payload).existsSync());
    final title = item.isText ? (item.text ?? '') : (item.fileName ?? 'Unbenannte Datei');

    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? const Color(0xBC20212C) : Colors.white.withValues(alpha: .80),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: .42)),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(17),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _showDetails(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(children: [
              _thumbnail(context, payload, available),
              const SizedBox(width: 11),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(
                    title,
                    maxLines: item.isText ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.25),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.isText ? _when(item.createdAt.toLocal()) : '${_size(item.sizeBytes)}  ·  ${_when(item.createdAt.toLocal())}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                    maxLines: 1,
                  ),
                ]),
              ),
              const SizedBox(width: 6),
              if (item.isText)
                _action(context, icon: Icons.copy_rounded, tip: 'Text kopieren', onPressed: () => _guard(context, () async {
                  await controller.copyText(item);
                  _notice(context, 'Kopiert');
                }))
              else if (!available)
                _action(context, icon: Icons.cloud_download_outlined, tip: 'Auf dieses Gerät laden', onPressed: () => _guard(context, () async {
                  await controller.downloadItem(item);
                  if (context.mounted) _notice(context, 'Heruntergeladen');
                }))
              else
                _action(context, icon: Icons.save_alt_rounded, tip: 'Datei speichern', onPressed: () => _saveFile(context)),
              PopupMenuButton<_ClipAction>(
                tooltip: 'Weitere Aktionen',
                icon: const Icon(Icons.more_vert_rounded, size: 20),
                onSelected: (value) => _onAction(context, value),
                itemBuilder: (menuContext) => [
                  if (!item.isText && available && (item.kind == ClipKind.image || item.kind == ClipKind.video) && (Platform.isIOS || Platform.isAndroid))
                    const PopupMenuItem(value: _ClipAction.photos, child: ListTile(leading: Icon(Icons.photo_library_outlined), title: Text('In Fotos sichern'), dense: true)),
                  if (!item.isText && available)
                    const PopupMenuItem(value: _ClipAction.share, child: ListTile(leading: Icon(Icons.ios_share_rounded), title: Text('Teilen'), dense: true)),
                  const PopupMenuItem(value: _ClipAction.delete, child: ListTile(leading: Icon(Icons.delete_outline_rounded), title: Text('Löschen'), dense: true)),
                ],
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _thumbnail(BuildContext context, String? payload, bool available) {
    final color = Theme.of(context).colorScheme.primary;
    if (item.kind == ClipKind.image && available && payload != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 46, height: 46,
          child: Image.file(File(payload), fit: BoxFit.cover, cacheWidth: 140, cacheHeight: 140,
            errorBuilder: (_, _, _) => Icon(_typeIcon)),
        ),
      );
    }
    return Container(
      width: 46, height: 46,
      decoration: BoxDecoration(color: color.withValues(alpha: .11), borderRadius: BorderRadius.circular(12)),
      child: Icon(_typeIcon, size: 22, color: color),
    );
  }

  Widget _action(BuildContext context, {required IconData icon, required String tip, required VoidCallback onPressed}) {
    return IconButton(
      tooltip: tip,
      icon: Icon(icon, size: 19),
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 40, minHeight: 42),
    );
  }

  Future<void> _onAction(BuildContext context, _ClipAction action) async {
    switch (action) {
      case _ClipAction.delete:
        await _guard(context, () => controller.deleteItem(item));
      case _ClipAction.share:
        final payload = controller.storage.payloadPath(item);
        if (payload == null) return;
        await _guard(context, () async {
          await SharePlus.instance.share(ShareParams(files: [XFile(payload)], text: item.fileName));
        });
      case _ClipAction.photos:
        await _guard(context, () async {
          await ExportService(controller.storage).saveToPhotos(item);
          if (context.mounted) _notice(context, 'In Fotos gespeichert');
        });
    }
  }

  Future<void> _saveFile(BuildContext context) async {
    await _guard(context, () async {
      final saved = await ExportService(controller.storage).saveAsFile(item);
      if (context.mounted && saved) _notice(context, 'Datei gespeichert');
    });
  }

  Future<void> _showDetails(BuildContext context) async {
    if (!item.isText) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, MediaQuery.viewInsetsOf(sheetContext).bottom + 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Text', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .57),
              child: SingleChildScrollView(child: SelectableText(item.text ?? '')),
            ),
            const SizedBox(height: 14),
            Align(alignment: Alignment.centerRight, child: IconButton.filledTonal(
              tooltip: 'Kopieren',
              icon: const Icon(Icons.copy_rounded),
              onPressed: () => _guard(context, () async {
                await controller.copyText(item);
                if (sheetContext.mounted) Navigator.pop(sheetContext);
                if (context.mounted) _notice(context, 'Kopiert');
              }),
            )),
          ]),
        ),
      ),
    );
  }

  Future<void> _guard(BuildContext context, Future<void> Function() task) async {
    try {
      await task();
    } catch (e) {
      if (context.mounted) _notice(context, 'Fehler: $e');
    }
  }

  void _notice(BuildContext context, String text) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _when(DateTime dt) {
    final now = DateTime.now();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) return 'Heute $hh:$mm';
    return '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')} · $hh:$mm';
  }
}

enum _ClipAction { photos, share, delete }
