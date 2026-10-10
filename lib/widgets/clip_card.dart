import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../models/clip_item.dart';
import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import 'ui.dart';

class ClipCard extends StatelessWidget {
  const ClipCard({super.key, required this.item, required this.controller});

  final ClipItem item;
  final AppController controller;

  IconData get _icon => switch (item.kind) {
        ClipKind.text => Icons.notes_rounded,
        ClipKind.image => Icons.image_outlined,
        ClipKind.video => Icons.movie_outlined,
        ClipKind.file => Icons.insert_drive_file_outlined,
      };

  void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copy(BuildContext context) async {
    await controller.copyText(item);
    await HapticFeedback.selectionClick();
    if (context.mounted) _toast(context, 'Kopiert');
  }

  Future<void> _share(String path) => SharePlus.instance.share(
        ShareParams(files: [XFile(path)], text: item.fileName),
      );

  Future<void> _download(BuildContext context) async {
    try {
      await controller.downloadItem(item);
    } catch (e) {
      if (context.mounted) _toast(context, AppController.describeError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    final kindColor = palette.kind(item.kind);
    final path = controller.storage.payloadPath(item);
    final origin = controller.originLabel(item);
    final hasImage = item.kind == ClipKind.image &&
        path != null &&
        File(path).existsSync();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      child: Panel(
        accent: kindColor,
        padding: EdgeInsets.zero,
        child: InkWell(
          onTap: item.isText
              ? () => _copy(context)
              : (item.hasLocalPayload && path != null ? () => _share(path) : null),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 6, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(_icon, size: 20, color: kindColor),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: item.isText
                          ? Text(
                              _preview(item.text ?? ''),
                              style: theme.textTheme.bodyLarge?.copyWith(height: 1.4),
                              maxLines: 6,
                              overflow: TextOverflow.ellipsis,
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.fileName ?? 'Datei',
                                  style: theme.textTheme.titleMedium,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  formatBytes(item.sizeBytes),
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                    ),
                    _menu(context, path),
                  ],
                ),
                if (hasImage) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.only(left: 32, right: 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 280),
                        child: Image.file(
                          File(path!),
                          fit: BoxFit.cover,
                          width: double.infinity,
                          cacheWidth: 1200,
                          gaplessPlayback: true,
                          errorBuilder: (context, error, stackTrace) =>
                              const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(left: 32, right: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              clockLabel(item.createdAt.toLocal()),
                              style: theme.textTheme.bodySmall,
                            ),
                            if (origin != null)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.devices_other_rounded,
                                    size: 13,
                                    color: palette.muted,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(origin, style: theme.textTheme.bodySmall),
                                ],
                              ),
                          ],
                        ),
                      ),
                      _action(context, path),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _action(BuildContext context, String? path) {
    if (item.isText) {
      return TextButton.icon(
        onPressed: () => _copy(context),
        icon: const Icon(Icons.copy_rounded, size: 18),
        label: const Text('Kopieren'),
      );
    }
    if (controller.isDownloading(item)) {
      final progress = controller.downloadProgress(item);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: progress == null || progress <= 0 ? null : progress,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              progress == null || progress <= 0
                  ? 'Lädt …'
                  : '${(progress * 100).round()} %',
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ],
        ),
      );
    }
    if (!item.hasLocalPayload) {
      return TextButton.icon(
        onPressed: () => _download(context),
        icon: const Icon(Icons.download_rounded, size: 18),
        label: const Text('Laden'),
      );
    }
    return TextButton.icon(
      onPressed: path == null ? null : () => _share(path),
      icon: const Icon(Icons.ios_share_rounded, size: 18),
      label: const Text('Teilen'),
    );
  }

  Widget _menu(BuildContext context, String? path) {
    return PopupMenuButton<String>(
      tooltip: 'Mehr',
      icon: Icon(Icons.more_horiz_rounded, color: HomeClipPalette.of(context).muted),
      onSelected: (value) async {
        switch (value) {
          case 'copy':
            await _copy(context);
          case 'share':
            if (path != null) await _share(path);
          case 'delete':
            await controller.deleteItem(item);
            if (context.mounted) _toast(context, 'Auf allen Geräten gelöscht');
        }
      },
      itemBuilder: (context) => [
        if (item.isText)
          const PopupMenuItem(value: 'copy', child: Text('Kopieren')),
        if (!item.isText && item.hasLocalPayload && path != null)
          const PopupMenuItem(value: 'share', child: Text('Teilen')),
        PopupMenuItem(
          value: 'delete',
          child: Text(
            'Löschen',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    );
  }

  String _preview(String text) =>
      text.length <= 600 ? text : '${text.substring(0, 600)}…';
}
