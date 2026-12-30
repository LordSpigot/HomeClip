import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../models/clip_item.dart';
import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import 'clip_actions.dart';
import 'format.dart';
import 'glass_surface.dart';
import 'media_tile.dart';

/// One compact entry in the HomeClip list.
///
/// Text: tap opens the full text, the trailing icon copies (and briefly turns
/// into a check mark). Media/files: tap opens the viewer or detail sheet, the
/// trailing icon downloads or saves. Right-click (desktop) or the "…" button
/// opens all actions.
bool get _isDesktop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

class ClipCard extends StatefulWidget {
  const ClipCard({
    super.key,
    required this.item,
    required this.controller,
    this.onDelete,
    this.selectionMode = false,
    this.selected = false,
    this.onSelect,
  });

  final ClipItem item;
  final AppController controller;

  /// Lets the list implement "delete with undo". Falls back to deleting
  /// immediately when null.
  final VoidCallback? onDelete;

  /// Multi-select: tap toggles the selection instead of opening.
  final bool selectionMode;
  final bool selected;

  /// Toggles this entry's selection (also starts selection mode).
  final VoidCallback? onSelect;

  @override
  State<ClipCard> createState() => _ClipCardState();
}

enum _ClipAction { open, link, copy, download, save, photos, share, pin, select, delete }

class _ClipCardState extends State<ClipCard> {
  bool _copied = false;
  bool _busy = false;
  Timer? _copiedTimer;

  ClipItem get item => widget.item;
  ClipActions get _actions => ClipActions(widget.controller, item);

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    final actions = _actions;
    final available = actions.isAvailable;
    final title = item.isText
        ? _previewOf(item.text ?? '')
        : (item.fileName ?? 'Unbenannte Datei');
    final origin = widget.controller.originLabel(item);
    final saved = widget.controller.savedLabel(item);
    final meta = <String>[
      if (!item.isText) formatBytes(item.sizeBytes),
      formatWhen(item.createdAt.toLocal()),
      ?origin,
      ?saved,
    ].join('  ·  ');

    return GestureDetector(
      onSecondaryTapUp: (details) => _showContextMenu(details.globalPosition),
      // Windows touchscreens (e.g. Surface): press and hold opens the same
      // menu as a right-click, since touch has no secondary button.
      onLongPressStart: _isDesktop && !widget.selectionMode
          ? (details) => _showContextMenu(details.globalPosition)
          : null,
      child: GlassCard(
        highlight: palette.kind(item.kind),
        selected: widget.selected,
        onTap: widget.selectionMode ? widget.onSelect : () => _run(_ClipAction.open),
        // Phones: long press starts multi-select (copy is the trailing button).
        onLongPress: !_isDesktop ? widget.onSelect : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
          child: Row(
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                child: widget.selectionMode
                    ? _SelectMark(key: const ValueKey('mark'), selected: widget.selected)
                    : ClipThumbnail(
                        key: const ValueKey('thumb'),
                        item: item,
                        controller: widget.controller,
                        size: 48,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text.rich(
                      TextSpan(children: [
                        if (item.pinned)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: Icon(Icons.push_pin_rounded, size: 14, color: theme.colorScheme.primary),
                            ),
                          ),
                        TextSpan(text: title),
                      ]),
                      maxLines: item.isText ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.mono(context, size: 11.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              if (!widget.selectionMode) ...[
                // Links (0.15+): open in the browser, right next to "copy".
                if (AppController.linkOf(item) != null)
                  IconButton(
                    tooltip: 'Im Browser öffnen',
                    onPressed: () => _run(_ClipAction.link),
                    constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                    icon: const Icon(Icons.open_in_new_rounded, size: 20),
                  ),
                _primaryButton(context, available),
                PopupMenuButton<_ClipAction>(
                  tooltip: 'Weitere Aktionen',
                  icon: Icon(Icons.more_horiz_rounded, size: 20, color: palette.muted),
                  onSelected: _run,
                  itemBuilder: (_) => _menuEntries(available),
                ),
              ] else
                const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    );
  }

  /// Only the first few hundred characters are ever visible in the two-line
  /// row, so long texts are not regex-processed in full on every rebuild.
  static String _previewOf(String text) {
    final head = text.length > 400 ? text.substring(0, 400) : text;
    return head.trim().replaceAll(RegExp(r'\s*\n\s*'), '  ⏎  ');
  }

  Widget _primaryButton(BuildContext context, bool available) {
    final palette = HomeClipPalette.of(context);
    if (_busy) {
      return const SizedBox(
        width: 40,
        height: 40,
        child: Padding(
          padding: EdgeInsets.all(11),
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    final canCopyFiles = widget.controller.canCopyFiles;
    final copyTip = item.kind == ClipKind.image ? 'Bild kopieren' : 'Datei kopieren';
    final (IconData icon, String tip, _ClipAction action) = item.isText
        ? (Icons.copy_rounded, 'Text kopieren', _ClipAction.copy)
        : !available
            ? (Icons.cloud_download_outlined,
                canCopyFiles ? 'Laden und kopieren' : 'Auf dieses Gerät laden', _ClipAction.download)
            : canCopyFiles
                ? (Icons.copy_rounded, copyTip, _ClipAction.copy)
                : (Icons.save_alt_rounded, 'Datei speichern', _ClipAction.save);
    return IconButton(
      tooltip: tip,
      onPressed: () => _run(action),
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        transitionBuilder: (child, animation) =>
            ScaleTransition(scale: animation, child: child),
        child: _copied
            ? Icon(Icons.check_rounded, key: const ValueKey('done'), size: 20, color: palette.online)
            : Icon(icon, key: ValueKey(icon), size: 20),
      ),
    );
  }

  List<PopupMenuEntry<_ClipAction>> _menuEntries(bool available) {
    PopupMenuItem<_ClipAction> entry(_ClipAction value, IconData icon, String label,
            {Color? color}) =>
        PopupMenuItem(
          value: value,
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(icon, color: color),
            title: Text(label, style: color == null ? null : TextStyle(color: color)),
          ),
        );
    final actions = _actions;
    return [
      if (AppController.linkOf(item) != null)
        entry(_ClipAction.link, Icons.open_in_new_rounded, 'Im Browser öffnen'),
      if (actions.canCopy) entry(_ClipAction.copy, Icons.copy_rounded, 'Kopieren'),
      if (!item.isText && !available)
        entry(_ClipAction.download, Icons.cloud_download_outlined,
            widget.controller.canCopyFiles ? 'Laden und kopieren' : 'Auf dieses Gerät laden'),
      if (!item.isText && available) entry(_ClipAction.save, Icons.save_alt_rounded, 'Speichern unter …'),
      if (available && actions.canSaveToPhotos)
        entry(_ClipAction.photos, Icons.photo_library_outlined, 'In Fotos sichern'),
      if (available) entry(_ClipAction.share, Icons.ios_share_rounded, 'Teilen'),
      entry(_ClipAction.pin, item.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
          item.pinned ? 'Lösen' : 'Anheften'),
      if (widget.onSelect != null)
        entry(_ClipAction.select, Icons.check_circle_outline_rounded, 'Auswählen'),
      const PopupMenuDivider(),
      entry(_ClipAction.delete, Icons.delete_outline_rounded, 'Löschen',
          color: HomeClipPalette.of(context).danger),
    ];
  }

  Future<void> _showContextMenu(Offset position) async {
    final overlay = Overlay.of(context).context.findRenderObject();
    if (overlay is! RenderBox) return;
    final choice = await showMenu<_ClipAction>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: _menuEntries(_actions.isAvailable),
    );
    if (choice != null) await _run(choice);
  }

  Future<void> _run(_ClipAction action) async {
    final actions = _actions;
    switch (action) {
      case _ClipAction.open:
        await _open();
      case _ClipAction.link:
        try {
          await widget.controller.openLink(item);
        } catch (e) {
          if (mounted) {
            ClipActions.notify(context, '$e'.replaceFirst(RegExp(r'^(Bad state|Exception): '), ''));
          }
        }
      case _ClipAction.copy:
        if (await actions.copy(context)) _flashCopied();
      case _ClipAction.download:
        setState(() => _busy = true);
        try {
          await actions.download(context);
        } finally {
          if (mounted) setState(() => _busy = false);
        }
      case _ClipAction.save:
        await actions.saveAs(context);
      case _ClipAction.photos:
        await actions.saveToPhotos(context);
      case _ClipAction.share:
        await actions.share(context);
      case _ClipAction.pin:
        await widget.controller.setPinned(item, !item.pinned);
        if (mounted) {
          ClipActions.notify(context, item.pinned ? 'Gelöst' : 'Angeheftet – bleibt oben und wird nie automatisch gelöscht');
        }
      case _ClipAction.select:
        widget.onSelect?.call();
      case _ClipAction.delete:
        if (widget.onDelete != null) {
          widget.onDelete!();
        } else {
          await widget.controller.deleteItem(item);
        }
    }
  }

  void _flashCopied() {
    if (!mounted) return;
    setState(() => _copied = true);
    ClipActions.notify(context, 'In die Zwischenablage kopiert');
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Future<void> _open() async {
    final actions = _actions;
    if (item.isText) {
      await _showText();
    } else if ((item.kind == ClipKind.image || item.kind == ClipKind.video) &&
        actions.isAvailableOnDisk) {
      await openMedia(context, widget.controller, item);
    } else {
      await _showFileDetails();
    }
  }

  Future<void> _showText() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final text = item.text ?? '';
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text('Text', style: theme.textTheme.titleLarge),
                    const Spacer(),
                    Text(
                      '${text.characters.length} Zeichen · ${formatWhen(item.createdAt.toLocal())}',
                      style: AppTheme.mono(context, size: 11.5),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(sheetContext).height * .55,
                  ),
                  child: GlassSurface(
                    padding: const EdgeInsets.all(16),
                    child: SingleChildScrollView(
                      child: SelectableText(text, style: theme.textTheme.bodyLarge),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (AppController.linkOf(item) != null) ...[
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      unawaited(_run(_ClipAction.link));
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Im Browser öffnen'),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    Expanded(
                      child: Builder(
                        builder: (buttonContext) => OutlinedButton.icon(
                          onPressed: () => _actions.share(buttonContext),
                          icon: const Icon(Icons.ios_share_rounded, size: 18),
                          label: const Text('Teilen'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () async {
                          final ok = await _actions.copy(context);
                          if (sheetContext.mounted) Navigator.pop(sheetContext);
                          if (ok) _flashCopied();
                        },
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('Kopieren'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showFileDetails() async {
    final choice = await showModalBottomSheet<_ClipAction>(
      context: context,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final palette = HomeClipPalette.of(sheetContext);
        final actions = _actions;
        final available = actions.isAvailable;
        final origin = widget.controller.originLabel(item);
        final color = palette.kind(item.kind);
        Widget action(_ClipAction value, IconData icon, String label, {Color? tint}) => ListTile(
              leading: Icon(icon, color: tint),
              title: Text(label, style: tint == null ? null : TextStyle(color: tint)),
              onTap: () => Navigator.pop(sheetContext, value),
            );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(kindIcon(item.kind), color: color, size: 28),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.fileName ?? 'Unbenannte Datei',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              [
                                kindLabel(item.kind),
                                formatBytes(item.sizeBytes),
                                formatWhen(item.createdAt.toLocal()),
                                ?origin,
                              ].join('  ·  '),
                              style: AppTheme.mono(context, size: 11.5),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (!available) ...[
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      'Diese Datei liegt noch nicht auf diesem Gerät. Lade sie zuerst '
                      'von einem verbundenen Gerät.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                if (!available)
                  action(_ClipAction.download, Icons.cloud_download_outlined,
                      widget.controller.canCopyFiles ? 'Laden und kopieren' : 'Auf dieses Gerät laden'),
                if (available && actions.canCopy)
                  action(_ClipAction.copy, Icons.copy_rounded, 'Kopieren'),
                if (available) action(_ClipAction.save, Icons.save_alt_rounded, 'Speichern unter …'),
                if (available && actions.canSaveToPhotos)
                  action(_ClipAction.photos, Icons.photo_library_outlined, 'In Fotos sichern'),
                if (available) action(_ClipAction.share, Icons.ios_share_rounded, 'Teilen'),
                action(_ClipAction.pin, item.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
                    item.pinned ? 'Lösen' : 'Anheften'),
                action(_ClipAction.delete, Icons.delete_outline_rounded, 'Löschen', tint: palette.danger),
              ],
            ),
          ),
        );
      },
    );
    if (choice != null && mounted) await _run(choice);
  }
}

class _SelectMark extends StatelessWidget {
  const _SelectMark({super.key, required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = HomeClipPalette.of(context);
    return SizedBox.square(
      dimension: 48,
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? scheme.primary : Colors.transparent,
            border: Border.all(color: selected ? scheme.primary : palette.muted, width: 2),
          ),
          child: selected ? Icon(Icons.check_rounded, size: 17, color: scheme.onPrimary) : null,
        ),
      ),
    );
  }
}
