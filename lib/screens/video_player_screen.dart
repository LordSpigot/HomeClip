import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../models/clip_item.dart';
import '../services/app_controller.dart';
import '../widgets/clip_actions.dart';
import '../widgets/format.dart';

/// Plays a downloaded video inside HomeClip (Android/iOS: system player
/// engine via video_player, Windows: Media Foundation via video_player_win).
class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({super.key, required this.controller, required this.item});

  final AppController controller;
  final ClipItem item;

  static Route<void> route({required AppController controller, required ClipItem item}) =>
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, _, _) => VideoPlayerScreen(controller: controller, item: item),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      );

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  VideoPlayerController? _video;
  String? _error;
  bool _chrome = true;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    final path = widget.controller.storage.payloadPath(widget.item);
    if (path == null || !await File(path).exists()) {
      setState(() => _error = 'Das Video liegt nicht auf diesem Gerät.');
      return;
    }
    final video = VideoPlayerController.file(File(path));
    try {
      await video.initialize();
      if (!mounted) {
        await video.dispose();
        return;
      }
      video.addListener(_onTick);
      setState(() => _video = video);
      await video.play();
      _scheduleHide();
    } catch (e) {
      await video.dispose();
      if (mounted) {
        setState(() => _error =
            'Dieses Video kann hier nicht abgespielt werden (Format nicht unterstützt). '
            'Über „Teilen“ oder „Speichern“ lässt es sich in einer anderen App öffnen.');
      }
    }
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && (_video?.value.isPlaying ?? false)) setState(() => _chrome = false);
    });
  }

  void _toggleChrome() {
    setState(() => _chrome = !_chrome);
    if (_chrome) _scheduleHide();
  }

  Future<void> _togglePlay() async {
    final video = _video;
    if (video == null) return;
    if (video.value.isPlaying) {
      await video.pause();
      setState(() => _chrome = true);
      _hideTimer?.cancel();
    } else {
      if (video.value.position >= video.value.duration) await video.seekTo(Duration.zero);
      await video.play();
      _scheduleHide();
    }
  }

  Future<void> _seekBy(Duration delta) async {
    final video = _video;
    if (video == null) return;
    final target = video.value.position + delta;
    await video.seekTo(target < Duration.zero ? Duration.zero : target);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    final video = _video;
    if (video != null) {
      video.removeListener(_onTick);
      unawaited(video.dispose());
    }
    super.dispose();
  }

  static String _time(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final actions = ClipActions(widget.controller, widget.item);
    final value = video?.value;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context),
          const SingleActivator(LogicalKeyboardKey.space): _togglePlay,
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _seekBy(const Duration(seconds: 10)),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _seekBy(const Duration(seconds: -10)),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleChrome,
              onDoubleTap: _togglePlay,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Center(
                    child: _error != null
                        ? Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(_error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white70)),
                          )
                        : video == null
                            ? const CircularProgressIndicator(color: Colors.white)
                            : AspectRatio(
                                aspectRatio: value!.aspectRatio <= 0 ? 16 / 9 : value.aspectRatio,
                                child: VideoPlayer(video),
                              ),
                  ),
                  AnimatedOpacity(
                    opacity: _chrome || video == null ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: IgnorePointer(
                      ignoring: !(_chrome || video == null),
                      child: _chromeLayer(context, actions, video, value),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chromeLayer(
    BuildContext context,
    ClipActions actions,
    VideoPlayerController? video,
    VideoPlayerValue? value,
  ) {
    final item = widget.item;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xB3000000), Color(0x00000000), Color(0x00000000), Color(0xCC000000)],
          stops: [0, .22, .7, 1],
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Schließen',
                  color: Colors.white,
                  onPressed: () => Navigator.maybePop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.fileName ?? 'Video',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                      Text('${formatBytes(item.sizeBytes)} · ${formatWhen(item.createdAt.toLocal())}',
                          style: const TextStyle(color: Colors.white60, fontSize: 12)),
                    ],
                  ),
                ),
                Builder(
                  builder: (buttonContext) => IconButton(
                    tooltip: 'Teilen',
                    color: Colors.white,
                    onPressed: () => actions.share(buttonContext),
                    icon: const Icon(Icons.ios_share_rounded),
                  ),
                ),
                if (actions.canSaveToPhotos)
                  IconButton(
                    tooltip: 'In Fotos sichern',
                    color: Colors.white,
                    onPressed: () => actions.saveToPhotos(context),
                    icon: const Icon(Icons.photo_library_outlined),
                  )
                else
                  IconButton(
                    tooltip: 'Speichern unter …',
                    color: Colors.white,
                    onPressed: () => actions.saveAs(context),
                    icon: const Icon(Icons.save_alt_rounded),
                  ),
              ],
            ),
            const Spacer(),
            if (video != null && value != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: value.isPlaying ? 'Pause' : 'Abspielen',
                      color: Colors.white,
                      iconSize: 32,
                      onPressed: _togglePlay,
                      icon: Icon(value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                    ),
                    Text(_time(value.position), style: const TextStyle(color: Colors.white, fontSize: 12)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: VideoProgressIndicator(
                        video,
                        allowScrubbing: true,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        colors: const VideoProgressColors(
                          playedColor: Color(0xFF8E7DFF),
                          bufferedColor: Color(0x55FFFFFF),
                          backgroundColor: Color(0x33FFFFFF),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(_time(value.duration), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    IconButton(
                      tooltip: value.volume == 0 ? 'Ton an' : 'Ton aus',
                      color: Colors.white,
                      onPressed: () => video.setVolume(value.volume == 0 ? 1 : 0),
                      icon: Icon(value.volume == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
