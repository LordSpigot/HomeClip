import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/clip_item.dart';
import '../services/app_controller.dart';
import '../widgets/clip_actions.dart';
import '../widgets/format.dart';

/// Full-screen image viewer with pinch/scroll zoom and quick actions.
class MediaViewerScreen extends StatefulWidget {
  const MediaViewerScreen({super.key, required this.controller, required this.item});

  final AppController controller;
  final ClipItem item;

  static String heroTag(ClipItem item) => 'clip-image-${item.id}';

  static Route<void> route({required AppController controller, required ClipItem item}) {
    return PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => MediaViewerScreen(controller: controller, item: item),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
  }

  @override
  State<MediaViewerScreen> createState() => _MediaViewerScreenState();
}

class _MediaViewerScreenState extends State<MediaViewerScreen> {
  final _transform = TransformationController();
  bool _chrome = true;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _toggleZoom(TapDownDetails details) {
    if (_transform.value != Matrix4.identity()) {
      _transform.value = Matrix4.identity();
      return;
    }
    final p = details.localPosition;
    _transform.value = Matrix4.identity()
      ..translateByDouble(-p.dx * 1.5, -p.dy * 1.5, 0, 1)
      ..scaleByDouble(2.5, 2.5, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    final actions = ClipActions(widget.controller, widget.item);
    final path = actions.payload;
    final item = widget.item;
    // Decode into a box of ~1.5x the screen (enough detail for zooming)
    // instead of the full camera resolution: a 48 MP photo would otherwise
    // need about 190 MB of RAM and can get HomeClip killed on older phones.
    // Smaller images are never upscaled (allowUpscaling defaults to false).
    final media = MediaQuery.of(context);
    final decodeBox =
        (media.size.longestSide * media.devicePixelRatio * 1.5).round().clamp(1024, 4096).toInt();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: Colors.black,
            extendBodyBehindAppBar: true,
            appBar: PreferredSize(
              preferredSize: const Size.fromHeight(kToolbarHeight),
              child: AnimatedOpacity(
                opacity: _chrome ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: IgnorePointer(
                  ignoring: !_chrome,
                  child: AppBar(
                    backgroundColor: Colors.black.withValues(alpha: .35),
                    foregroundColor: Colors.white,
                    systemOverlayStyle: SystemUiOverlayStyle.light,
                    leading: IconButton(
                      tooltip: 'Schließen',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.maybePop(context),
                    ),
                    title: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.fileName ?? 'Bild',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                        Text(
                          '${formatBytes(item.sizeBytes)} · ${formatWhen(item.createdAt.toLocal())}',
                          style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: .7)),
                        ),
                      ],
                    ),
                    actions: [
                      if (actions.canCopy)
                        IconButton(
                          tooltip: 'Bild kopieren',
                          icon: const Icon(Icons.copy_rounded),
                          onPressed: () async {
                            if (await actions.copy(context) && context.mounted) {
                              ClipActions.notify(context, 'In die Zwischenablage kopiert');
                            }
                          },
                        ),
                      if (actions.canSaveToPhotos)
                        IconButton(
                          tooltip: 'In Fotos sichern',
                          icon: const Icon(Icons.photo_library_outlined),
                          onPressed: () => actions.saveToPhotos(context),
                        ),
                      IconButton(
                        tooltip: 'Speichern unter …',
                        icon: const Icon(Icons.save_alt_rounded),
                        onPressed: () => actions.saveAs(context),
                      ),
                      Builder(
                        builder: (buttonContext) => IconButton(
                          tooltip: 'Teilen',
                          icon: const Icon(Icons.ios_share_rounded),
                          onPressed: () => actions.share(buttonContext),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
              ),
            ),
            body: GestureDetector(
              onTap: () => setState(() => _chrome = !_chrome),
              onDoubleTapDown: _toggleZoom,
              onDoubleTap: () {},
              child: InteractiveViewer(
                transformationController: _transform,
                minScale: 1,
                maxScale: 6,
                child: SizedBox.expand(
                  child: Hero(
                    tag: MediaViewerScreen.heroTag(item),
                    child: path == null
                        ? const SizedBox.shrink()
                        : Image(
                            image: ResizeImage(
                              FileImage(File(path)),
                              width: decodeBox,
                              height: decodeBox,
                              policy: ResizeImagePolicy.fit,
                            ),
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                            errorBuilder: (_, _, _) => const Center(
                              child: Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
