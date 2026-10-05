import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../models/clip_item.dart';
import '../services/app_controller.dart';

class ClipCard extends StatelessWidget {
  const ClipCard({super.key, required this.item, required this.controller});

  final ClipItem item;
  final AppController controller;

  String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  IconData get _icon => switch (item.kind) {
        ClipKind.text => Icons.notes_rounded,
        ClipKind.image => Icons.image_rounded,
        ClipKind.video => Icons.movie_rounded,
        ClipKind.file => Icons.insert_drive_file_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final path = controller.storage.payloadPath(item);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(_icon),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.isText ? _preview(item.text ?? '') : (item.fileName ?? 'Datei'),
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: item.isText ? 4 : 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (value) async {
                    if (value == 'delete') await controller.deleteItem(item);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'delete', child: Text('Löschen')),
                  ],
                ),
              ],
            ),
            if (!item.isText) ...[
              const SizedBox(height: 8),
              Text('${_size(item.sizeBytes)}${item.mimeType == null ? '' : ' · ${item.mimeType}'}'),
              if (item.kind == ClipKind.image && path != null && File(path).existsSync()) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: Image.file(File(path), fit: BoxFit.contain),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  _when(item.createdAt.toLocal()),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Spacer(),
                if (item.isText)
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      await controller.copyText(item);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('In die Zwischenablage kopiert')),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Kopieren'),
                  )
                else if (!item.hasLocalPayload)
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      try {
                        await controller.downloadItem(item);
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                        }
                      }
                    },
                    icon: const Icon(Icons.download_rounded),
                    label: const Text('Laden'),
                  )
                else
                  FilledButton.tonalIcon(
                    onPressed: path == null
                        ? null
                        : () => SharePlus.instance.share(
                              ShareParams(files: [XFile(path)], text: item.fileName),
                            ),
                    icon: const Icon(Icons.ios_share_rounded),
                    label: const Text('Teilen'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _preview(String text) => text.length <= 280 ? text : '${text.substring(0, 280)}…';

  String _when(DateTime dt) {
    final now = DateTime.now();
    final sameDay = dt.year == now.year && dt.month == now.month && dt.day == now.day;
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (sameDay) return 'Heute · $hh:$mm';
    return '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}.${dt.year} · $hh:$mm';
  }
}
