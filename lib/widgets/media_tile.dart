import 'dart:io';

import 'package:flutter/material.dart';

import '../models/clip_item.dart';
import '../screens/media_viewer_screen.dart';
import '../screens/video_player_screen.dart';
import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import 'clip_actions.dart';
import 'format.dart';

/// Opens a photo in the viewer or a video in the player; downloads it first
/// if it is not on this device yet. Returns false if nothing was opened.
Future<bool> openMedia(BuildContext context, AppController controller, ClipItem item) async {
  var actions = ClipActions(controller, item);
  if (!actions.isAvailable) {
    await actions.download(context, copy: false);
    final fresh = controller.storage.byId(item.id);
    if (fresh == null || !context.mounted) return false;
    item = fresh;
    actions = ClipActions(controller, item);
    if (!actions.isAvailable) return false;
  }
  if (!actions.isAvailableOnDisk || !context.mounted) return false;
  if (item.kind == ClipKind.image) {
    await Navigator.of(context).push(MediaViewerScreen.route(controller: controller, item: item));
    return true;
  }
  if (item.kind == ClipKind.video) {
    await Navigator.of(context).push(VideoPlayerScreen.route(controller: controller, item: item));
    return true;
  }
  return false;
}

/// Square-ish preview of a clip: photo, video frame (with play badge) or a
/// kind icon. Used in list rows (small) and in the gallery grid (large).
class ClipThumbnail extends StatelessWidget {
  const ClipThumbnail({
    super.key,
    required this.item,
    required this.controller,
    this.size,
    this.radius = 8,
    this.decodeWidth = 144,
  });

  final ClipItem item;
  final AppController controller;

  /// Fixed square size; null = fill the parent.
  final double? size;
  final double radius;
  final int decodeWidth;

  @override
  Widget build(BuildContext context) {
    final palette = HomeClipPalette.of(context);
    final color = palette.kind(item.kind);
    final path = controller.storage.payloadPath(item);
    final shape = BorderRadius.circular(radius);
    Widget icon() => _IconTile(item: item, color: color, radius: shape, size: size);

    Widget content;
    if (item.kind == ClipKind.image && path != null) {
      content = Hero(
        tag: MediaViewerScreen.heroTag(item),
        child: Image.file(
          File(path),
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: decodeWidth,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => icon(),
        ),
      );
    } else if (item.kind == ClipKind.video && path != null) {
      final cached = controller.thumbnails.cached(item);
      content = Stack(
        fit: size == null ? StackFit.expand : StackFit.loose,
        alignment: Alignment.center,
        children: [
          if (cached != null)
            _frame(cached, icon)
          else
            FutureBuilder<String?>(
              future: controller.thumbnails.videoThumbnail(item),
              builder: (context, snap) =>
                  snap.data == null ? icon() : _frame(snap.data!, icon),
            ),
          _PlayBadge(small: (size ?? 100) < 64),
        ],
      );
    } else {
      content = icon();
    }

    final framed = ClipRRect(
      borderRadius: shape,
      child: size == null ? content : SizedBox.square(dimension: size, child: content),
    );
    if (item.isText || path != null) return framed;
    // Not downloaded yet: dimmed with a cloud badge.
    return Stack(
      clipBehavior: Clip.none,
      fit: size == null ? StackFit.expand : StackFit.loose,
      children: [
        Opacity(opacity: 0.65, child: framed),
        Positioned(
          right: size == null ? 8 : -3,
          bottom: size == null ? 8 : -3,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: palette.canvas,
              shape: BoxShape.circle,
              border: Border.all(color: palette.cardBorder),
            ),
            child: Icon(Icons.cloud_download_outlined, size: size == null ? 16 : 11, color: palette.muted),
          ),
        ),
      ],
    );
  }

  Widget _frame(String path, Widget Function() fallback) => Image.file(
        File(path),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: decodeWidth,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback(),
      );
}

class _PlayBadge extends StatelessWidget {
  const _PlayBadge({required this.small});
  final bool small;

  @override
  Widget build(BuildContext context) {
    final d = small ? 20.0 : 40.0;
    return IgnorePointer(
      child: Container(
        width: d,
        height: d,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: .55),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: .7), width: small ? 1 : 1.5),
        ),
        child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: small ? 14 : 26),
      ),
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.item, required this.color, required this.radius, this.size});
  final ClipItem item;
  final Color color;
  final BorderRadius radius;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final isLink = item.isText && looksLikeUrl(item.text ?? '');
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        color: color.withValues(alpha: .14),
        border: Border.all(color: color.withValues(alpha: .18)),
      ),
      child: Icon(
        isLink ? Icons.link_rounded : kindIcon(item.kind),
        size: size == null ? 34 : 22,
        color: color,
      ),
    );
  }
}

/// One cell of the gallery grid.
class GalleryTile extends StatelessWidget {
  const GalleryTile({
    super.key,
    required this.item,
    required this.controller,
    required this.selected,
    required this.selectionMode,
    required this.onTap,
    required this.onLongPress,
  });

  final ClipItem item;
  final AppController controller;
  final bool selected;
  final bool selectionMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: '${kindLabel(item.kind)} ${item.fileName ?? ''}',
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTap: onLongPress,
        child: AnimatedScale(
          scale: selected ? .92 : 1,
          duration: const Duration(milliseconds: 140),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipThumbnail(item: item, controller: controller, radius: 6, decodeWidth: 360),
              if (item.pinned)
                const Positioned(
                  left: 6,
                  top: 6,
                  child: Icon(Icons.push_pin_rounded, size: 16, color: Colors.white,
                      shadows: [Shadow(blurRadius: 6, color: Colors.black54)]),
                ),
              if (selectionMode)
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? scheme.primary : Colors.black.withValues(alpha: .35),
                      border: Border.all(color: Colors.white, width: 1.6),
                    ),
                    child: selected
                        ? Icon(Icons.check_rounded, size: 16, color: scheme.onPrimary)
                        : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
