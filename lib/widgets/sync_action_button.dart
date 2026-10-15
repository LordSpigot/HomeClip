import 'dart:async';

import 'package:flutter/material.dart';

/// A stable, low-overhead sync action for the app bar.
///
/// The icon never swaps to a spinner: a short sync would otherwise flash and
/// shift the visual weight of the toolbar every time a peer reports a change.
/// Busy feedback appears only after a sustained sync and is a static dot,
/// rather than a continuously animating progress indicator.
class SyncActionButton extends StatefulWidget {
  const SyncActionButton({
    super.key,
    required this.syncing,
    required this.onPressed,
    required this.tooltip,
  });

  final bool syncing;
  final VoidCallback onPressed;
  final String tooltip;

  @override
  State<SyncActionButton> createState() => _SyncActionButtonState();
}

class _SyncActionButtonState extends State<SyncActionButton> {
  static const _showDelay = Duration(milliseconds: 350);
  static const _hideDelay = Duration(milliseconds: 250);

  Timer? _showTimer;
  Timer? _hideTimer;
  bool _showActivity = false;

  @override
  void initState() {
    super.initState();
    _updateIndicator();
  }

  @override
  void didUpdateWidget(covariant SyncActionButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.syncing != widget.syncing) _updateIndicator();
  }

  void _updateIndicator() {
    _showTimer?.cancel();
    _hideTimer?.cancel();
    if (widget.syncing) {
      if (!_showActivity) {
        _showTimer = Timer(_showDelay, () {
          if (mounted && widget.syncing) {
            setState(() => _showActivity = true);
          }
        });
      }
    } else if (_showActivity) {
      _hideTimer = Timer(_hideDelay, () {
        if (mounted && !widget.syncing) {
          setState(() => _showActivity = false);
        }
      });
    }
  }

  @override
  void dispose() {
    _showTimer?.cancel();
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface;
    return IconButton(
      tooltip: widget.tooltip,
      // Do not allow overlapping sync requests, but keep the icon's enabled
      // appearance stable during short, automatic background syncs.
      onPressed: () {
        if (!widget.syncing) widget.onPressed();
      },
      icon: SizedBox.square(
        dimension: 24,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            const Icon(Icons.sync_rounded, size: 23),
            if (_showActivity)
              Positioned(
                key: const Key('homeclip-sync-activity'),
                right: -1,
                bottom: -1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Theme.of(context).colorScheme.surface,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox.square(dimension: 6),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
