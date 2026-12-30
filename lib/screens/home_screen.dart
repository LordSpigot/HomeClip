import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/battery_info.dart';
import '../models/clip_item.dart';
import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/clip_actions.dart';
import '../widgets/clip_card.dart';
import '../widgets/format.dart';
import '../widgets/glass_surface.dart';
import '../widgets/homeclip_logo.dart';
import '../widgets/media_tile.dart';
import '../widgets/sync_action_button.dart';
import 'network_diagnostics_screen.dart';
import 'settings_screen.dart';

bool get _isDesktop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller, this.clipboardTextReader});
  final AppController controller;

  /// Optional reader for widget tests; defaults to the platform clipboard.
  final Future<String?> Function()? clipboardTextReader;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'search');
  final _keys = FocusScopeNode(debugLabel: 'home-shortcuts');
  final _pendingDeletes = <String, ClipItem>{};
  ClipKind? _filter;
  String _query = '';
  bool _addFlowOpen = false;
  bool _dragging = false;

  /// Multi-select (long press on phones, "Auswählen" / checkbox on desktop).
  final Set<String> _selected = {};
  bool get _selecting => _selected.isNotEmpty;

  bool get _gallery => controller.viewMode == 'grid';

  void _toggleSelect(ClipItem item) {
    setState(() {
      if (!_selected.remove(item.id)) _selected.add(item.id);
    });
  }

  AppController get controller => widget.controller;
  StreamSubscription<String>? _noticeSub;

  @override
  void initState() {
    super.initState();
    _noticeSub = controller.notices.listen((message) {
      if (mounted) ClipActions.notify(context, message);
    });
    controller.startShareInbox();
    controller.startNotifications();
    _search.addListener(() {
      final q = _search.text.trim().toLowerCase();
      if (q != _query) setState(() => _query = q);
    });
  }

  @override
  void dispose() {
    _noticeSub?.cancel();
    // Commit deletions whose undo snackbar is still visible.
    for (final item in _pendingDeletes.values) {
      controller.deleteItem(item);
    }
    _pendingDeletes.clear();
    _search.dispose();
    _searchFocus.dispose();
    _keys.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ data --

  List<ClipItem> get _visible =>
      controller.items.where((e) => !_pendingDeletes.containsKey(e.id)).toList();

  bool _matches(ClipItem item) {
    if (_gallery && item.kind != ClipKind.image && item.kind != ClipKind.video) return false;
    if (_filter != null && item.kind != _filter) return false;
    if (_query.isEmpty) return true;
    final haystack = (item.isText ? item.text : item.fileName) ?? '';
    return haystack.toLowerCase().contains(_query);
  }

  void _deleteWithUndo(ClipItem item) {
    setState(() => _pendingDeletes[item.id] = item);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    final label = item.isText ? 'Text' : (item.fileName ?? kindLabel(item.kind));
    messenger
        .showSnackBar(
          SnackBar(
            content: Text('„${_shorten(label)}“ gelöscht'),
            duration: const Duration(seconds: 4),
            action: SnackBarAction(label: 'Rückgängig', onPressed: () {}),
          ),
        )
        .closed
        .then((reason) {
      final pending = _pendingDeletes.remove(item.id);
      if (pending == null) return;
      if (reason == SnackBarClosedReason.action) {
        if (mounted) setState(() {});
      } else {
        controller.deleteItem(pending);
      }
    });
  }

  void _deleteSelected() {
    final items = _visible.where((i) => _selected.contains(i.id)).toList();
    if (items.isEmpty) return;
    setState(() {
      for (final item in items) {
        _pendingDeletes[item.id] = item;
      }
      _selected.clear();
    });
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger
        .showSnackBar(
          SnackBar(
            content: Text(items.length == 1 ? '1 Eintrag gelöscht' : '${items.length} Einträge gelöscht'),
            duration: const Duration(seconds: 5),
            action: SnackBarAction(label: 'Rückgängig', onPressed: () {}),
          ),
        )
        .closed
        .then((reason) {
      final pending = [
        for (final item in items)
          if (_pendingDeletes.remove(item.id) != null) item,
      ];
      if (pending.isEmpty) return;
      if (reason == SnackBarClosedReason.action) {
        if (mounted) setState(() {});
      } else {
        unawaited(controller.deleteItems(pending));
      }
    });
  }

  Future<void> _pinSelected() async {
    final items = _visible.where((i) => _selected.contains(i.id)).toList();
    // Pin all unless every selected entry is already pinned (then unpin).
    final pin = !items.every((i) => i.pinned);
    for (final item in items) {
      await controller.setPinned(item, pin);
    }
    if (!mounted) return;
    setState(_selected.clear);
    ClipActions.notify(context, pin ? 'Angeheftet' : 'Gelöst');
  }

  static String _shorten(String s) {
    final flat = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length <= 28 ? flat : '${flat.substring(0, 27)}…';
  }

  // ------------------------------------------------------------- shortcuts --

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final mod = keyboard.isControlPressed || keyboard.isMetaPressed;
    final key = event.logicalKey;
    final typing = _searchFocus.hasFocus;
    if (mod && key == LogicalKeyboardKey.keyF) {
      _searchFocus.requestFocus();
      _search.selection = TextSelection(baseOffset: 0, extentOffset: _search.text.length);
      return KeyEventResult.handled;
    }
    if (mod && key == LogicalKeyboardKey.keyN) {
      _textSheet();
      return KeyEventResult.handled;
    }
    if (mod && key == LogicalKeyboardKey.keyV && !typing) {
      _startAdd();
      return KeyEventResult.handled;
    }
    if ((mod && key == LogicalKeyboardKey.keyR) || key == LogicalKeyboardKey.f5) {
      unawaited(_syncTapped());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && _selecting) {
      setState(_selected.clear);
      return KeyEventResult.handled;
    }
    if (mod && key == LogicalKeyboardKey.keyA && !typing && _selecting) {
      setState(() => _selected.addAll(_visible.where(_matches).map((i) => i.id)));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete && _selecting && !typing) {
      _deleteSelected();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && (typing || _query.isNotEmpty || _filter != null)) {
      _search.clear();
      setState(() => _filter = null);
      _searchFocus.unfocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ----------------------------------------------------------------- build --

  @override
  Widget build(BuildContext context) {
    // The app shell no longer rebuilds on every controller event, so the
    // home screen subscribes itself (pushed routes already do the same).
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final all = _visible;
    final items = all.where(_matches).toList();
    final topInset = MediaQuery.paddingOf(context).top;
    // Entries deleted elsewhere drop out of the selection.
    _selected.removeWhere((id) => !all.any((i) => i.id == id));

    return FocusScope(
      node: _keys,
      autofocus: true,
      onKeyEvent: _onKey,
      child: _dropZone(context, GlassBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: RefreshIndicator(
            edgeOffset: topInset + 64,
            onRefresh: _syncTapped,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                _selecting ? _selectionBar(context, items) : _appBar(context),
                SliverToBoxAdapter(child: _centered(_toolbar(context, all))),
                if (controller.zipping != null || controller.legacyPeerHost != null)
                  SliverToBoxAdapter(child: _centered(_banners(context))),
                if (items.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _EmptyState(
                      filtered: all.isNotEmpty,
                      onReset: () {
                        _search.clear();
                        setState(() => _filter = null);
                      },
                    ),
                  )
                else if (_gallery)
                  ..._gallerySections(items)
                else
                  ..._sections(items),
                const SliverToBoxAdapter(child: SizedBox(height: 120)),
              ],
            ),
          ),
          floatingActionButton: _selecting
              ? null
              : _AddButton(
                  tooltip: _isDesktop ? 'Neuer Eintrag (Strg+V / Strg+N)' : 'Neuen Eintrag hinzufügen',
                  onPressed: _startAdd,
                ),
        ),
      )),
    );
  }

  /// Windows: drop files anywhere on the window to add them.
  Widget _dropZone(BuildContext context, Widget child) {
    if (!Platform.isWindows) return child;
    final theme = Theme.of(context);
    return DropTarget(
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (detail) {
        setState(() => _dragging = false);
        final paths = detail.files.map((f) => f.path).where((p) => p.isNotEmpty).toList();
        if (paths.isNotEmpty) unawaited(controller.addDroppedPaths(paths));
      },
      child: Stack(
        children: [
          child,
          if (_dragging)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  margin: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: .12),
                    border: Border.all(color: theme.colorScheme.primary, width: 2.5),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.file_download_rounded, size: 56, color: theme.colorScheme.primary),
                        const SizedBox(height: 10),
                        Text('Loslassen zum Hinzufügen', style: theme.textTheme.titleMedium),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Keeps content at a comfortable reading width on tablets and Windows.
  Widget _centered(Widget child) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: child,
        ),
      );

  Widget _appBar(BuildContext context) {
    return SliverAppBar(
      pinned: true,
      toolbarHeight: 64,
      automaticallyImplyLeading: false,
      backgroundColor: Colors.transparent,
      flexibleSpace: const GlassBarBackground(),
      titleSpacing: 0,
      title: _centered(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              // Scales down instead of overflowing on very narrow phones.
              const Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: HomeClipWordmark(logoSize: 32),
                  ),
                ),
              ),
              _PeerPill(
                count: controller.peerCount,
                starting: controller.networkStarting,
                onTap: _showPeers,
              ),
              if (controller.webRunning)
                IconButton(
                  tooltip: 'Webserver aktiv – PIN ${controller.webPin ?? ''}',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SettingsScreen(controller: controller),
                    ),
                  ),
                  icon: Icon(Icons.language_rounded, color: HomeClipPalette.of(context).online),
                ),
              const SizedBox(width: 4),
              SyncActionButton(
                syncing: controller.syncing,
                tooltip: _isDesktop ? 'Synchronisieren (F5)' : 'Synchronisieren',
                onPressed: () => unawaited(_syncTapped()),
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _selectionBar(BuildContext context, List<ClipItem> items) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    final chosen = items.where((i) => _selected.contains(i.id)).toList();
    final allPinned = chosen.isNotEmpty && chosen.every((i) => i.pinned);
    return SliverAppBar(
      pinned: true,
      toolbarHeight: 64,
      automaticallyImplyLeading: false,
      backgroundColor: Colors.transparent,
      flexibleSpace: const GlassBarBackground(),
      titleSpacing: 0,
      title: _centered(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Auswahl beenden (Esc)',
                onPressed: () => setState(_selected.clear),
                icon: const Icon(Icons.close_rounded),
              ),
              const SizedBox(width: 4),
              BrandBadge(child: Text('${_selected.length}')),
              const SizedBox(width: 10),
              Expanded(
                child: Text('ausgewählt',
                    style: theme.textTheme.titleMedium, overflow: TextOverflow.ellipsis),
              ),
              IconButton(
                tooltip: _isDesktop ? 'Alle auswählen (Strg+A)' : 'Alle auswählen',
                onPressed: () => setState(() => _selected.addAll(items.map((i) => i.id))),
                icon: const Icon(Icons.select_all_rounded),
              ),
              IconButton(
                tooltip: allPinned ? 'Lösen' : 'Anheften',
                onPressed: _pinSelected,
                icon: Icon(allPinned ? Icons.push_pin_outlined : Icons.push_pin_rounded),
              ),
              IconButton(
                tooltip: _isDesktop ? 'Löschen (Entf)' : 'Löschen',
                onPressed: _deleteSelected,
                icon: Icon(Icons.delete_outline_rounded, color: palette.danger),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _banners(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: Column(
        children: [
          if (controller.zipping != null)
            GlassSurface(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Packe Ordner „${controller.zipping}“ als ZIP …',
                      style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(minHeight: 3),
                ],
              ),
            ),
          if (controller.legacyPeerHost != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: GlassSurface(
                tint: palette.warning.withValues(alpha: .12),
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(Icons.system_update_rounded, color: palette.warning),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Ein Gerät (${controller.legacyPeerHost}) nutzt noch eine ältere '
                        'HomeClip-Version. Bitte dort auf 0.12 aktualisieren – sonst '
                        'können sich die Geräte nicht mehr verbinden.',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurface),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _toolbar(BuildContext context, List<ClipItem> all) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    final counts = <ClipKind, int>{};
    for (final item in all) {
      counts[item.kind] = (counts[item.kind] ?? 0) + 1;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
            child: Row(
              children: [
                Icon(Icons.lock_rounded, size: 14, color: palette.online),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${all.length} ${all.length == 1 ? 'Eintrag' : 'Einträge'} · '
                    '${formatBytes(controller.storageUsage.totalBytes)} lokal · verschlüsselt',
                    style: AppTheme.mono(context, size: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                _ViewToggle(
                  gallery: _gallery,
                  onChanged: (grid) {
                    setState(() {
                      if (grid && (_filter == ClipKind.text || _filter == ClipKind.file)) _filter = null;
                    });
                    unawaited(controller.setViewMode(grid ? 'grid' : 'list'));
                  },
                ),
              ],
            ),
          ),
          TextField(
            controller: _search,
            focusNode: _searchFocus,
            textInputAction: TextInputAction.search,
            onTapOutside: (_) => _searchFocus.unfocus(),
            decoration: InputDecoration(
              hintText: 'Ablage durchsuchen',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      tooltip: 'Suche leeren',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: _search.clear,
                    )
                  : (_isDesktop
                      ? Padding(
                          padding: const EdgeInsets.only(right: 14),
                          child: Center(
                            widthFactor: 1,
                            child: Text('Strg F', style: theme.textTheme.labelSmall),
                          ),
                        )
                      : null),
            ),
          ),
          if (all.isNotEmpty) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _chip(
                    label: _gallery ? 'Fotos & Videos' : 'Alle',
                    count: _gallery
                        ? (counts[ClipKind.image] ?? 0) + (counts[ClipKind.video] ?? 0)
                        : all.length,
                    selected: _filter == null,
                    onTap: () => setState(() => _filter = null),
                  ),
                  for (final kind in ClipKind.values)
                    if (((counts[kind] ?? 0) > 0 || _filter == kind) &&
                        (!_gallery || kind == ClipKind.image || kind == ClipKind.video))
                      _chip(
                        label: kindPlural(kind),
                        count: counts[kind] ?? 0,
                        icon: kindIcon(kind),
                        color: palette.kind(kind),
                        selected: _filter == kind,
                        onTap: () => setState(() => _filter = _filter == kind ? null : kind),
                      ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip({
    required String label,
    required int count,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
    Color? color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final palette = HomeClipPalette.of(context);
    // Geist tab: selected = inverted ink pill, others hairline pills.
    final fg = selected ? scheme.surface : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        selected: selected,
        onSelected: (_) => onTap(),
        avatar: icon == null ? null : Icon(icon, size: 15, color: selected ? fg : color),
        side: BorderSide(color: selected ? scheme.onSurface : palette.cardBorder),
        label: Text.rich(
          TextSpan(
            text: label,
            style: TextStyle(color: fg, fontWeight: FontWeight.w500),
            children: [
              TextSpan(
                text: '  $count',
                style: AppTheme.mono(context, size: 11.5, color: selected ? fg.withValues(alpha: .7) : palette.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _sections(List<ClipItem> items) {
    // Insertion-ordered map: one section per bucket even if clocks of
    // different devices make the sort order slightly non-monotonic.
    final groups = <String, List<ClipItem>>{};
    final now = DateTime.now();
    for (final item in items) {
      final key = item.pinned ? 'Angeheftet' : dayBucket(item.createdAt.toLocal(), now: now);
      groups.putIfAbsent(key, () => <ClipItem>[]).add(item);
    }
    final slivers = <Widget>[];
    for (final group in groups.entries) {
      slivers.add(
        SliverToBoxAdapter(
          child: _centered(
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: SectionLabel(
                group.key,
                trailing: Text(
                  '${group.value.length}',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            ),
          ),
        ),
      );
      slivers.add(
        SliverList.builder(
          itemCount: group.value.length,
          itemBuilder: (context, index) {
            final item = group.value[index];
            return _centered(
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Dismissible(
                  key: ValueKey('clip-${item.id}'),
                  direction: _selecting ? DismissDirection.none : DismissDirection.endToStart,
                  background: const _DeleteBackground(),
                  onDismissed: (_) => _deleteWithUndo(item),
                  child: ClipCard(
                    key: ValueKey('card-${item.id}'),
                    item: item,
                    controller: controller,
                    onDelete: () => _deleteWithUndo(item),
                    selectionMode: _selecting,
                    selected: _selected.contains(item.id),
                    onSelect: () => _toggleSelect(item),
                  ),
                ),
              ),
            );
          },
        ),
      );
    }
    return slivers;
  }

  List<Widget> _gallerySections(List<ClipItem> items) {
    final groups = <String, List<ClipItem>>{};
    final now = DateTime.now();
    for (final item in items) {
      final key = item.pinned ? 'Angeheftet' : dayBucket(item.createdAt.toLocal(), now: now);
      groups.putIfAbsent(key, () => <ClipItem>[]).add(item);
    }
    final width = MediaQuery.sizeOf(context).width;
    final side = width > 888 ? (width - 860) / 2 + 14 : 14.0;
    final slivers = <Widget>[];
    for (final group in groups.entries) {
      slivers.add(SliverToBoxAdapter(
        child: _centered(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: SectionLabel(group.key,
              trailing: Text('${group.value.length}', style: Theme.of(context).textTheme.labelSmall)),
        )),
      ));
      slivers.add(SliverPadding(
        padding: EdgeInsets.fromLTRB(side, 0, side, 6),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: _isDesktop ? 180 : 132,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
          ),
          itemCount: group.value.length,
          itemBuilder: (context, index) {
            final item = group.value[index];
            return GalleryTile(
              key: ValueKey('tile-${item.id}'),
              item: item,
              controller: controller,
              selected: _selected.contains(item.id),
              selectionMode: _selecting,
              onTap: () {
                if (_selecting) {
                  _toggleSelect(item);
                } else {
                  unawaited(_guard(() async {
                    await openMedia(context, controller, item);
                  }));
                }
              },
              onLongPress: () => _toggleSelect(item),
            );
          },
        ),
      ));
    }
    return slivers;
  }

  // ------------------------------------------------------------- adding ----

  /// Sync button, pull-to-refresh, F5 (0.15+): reconnects first, so one tap
  /// is enough; says so when no other device can be reached.
  Future<void> _syncTapped() async {
    try {
      final message = await controller.syncInteractive();
      if (mounted && message.startsWith('Kein')) ClipActions.notify(context, message);
    } catch (e) {
      if (mounted) ClipActions.notify(context, '$e'.replaceFirst(RegExp(r'^(Bad state|Exception): '), ''));
    }
  }

  Future<void> _startAdd() async {
    // A slow native clipboard provider must never block the first frame of the
    // Add menu on Android. Opening a menu is also a clearer explicit action.
    if (_addFlowOpen) return;
    _addFlowOpen = true;
    try {
      // Windows (0.15+): a picture or copied files are added right away;
      // only plain text still asks first.
      final added = await controller.addFromSystemClipboard().then<String?>(
        (value) => value,
        onError: (Object e) {
          if (mounted) ClipActions.notify(context, '$e'.replaceFirst(RegExp(r'^(Bad state|Exception): '), ''));
          return 'error';
        },
      );
      if (!mounted) return;
      if (added != null) {
        if (added != 'error') ClipActions.notify(context, added);
        return;
      }
      if (Theme.of(context).platform == TargetPlatform.android) {
        await _showChoices();
      } else {
        await _confirmClipboard(fallbackToChoices: true);
      }
    } finally {
      _addFlowOpen = false;
    }
  }

  Future<void> _confirmClipboard({required bool fallbackToChoices}) async {
    String? clipboardText;
    try {
      final reader = widget.clipboardTextReader ??
          () async => (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      clipboardText = await reader().timeout(const Duration(seconds: 3));
    } on TimeoutException {
      if (mounted) {
        ClipActions.notify(context, 'Zwischenablage antwortet nicht. Bitte Text manuell hinzufügen.');
      }
    } catch (_) {
      if (mounted) {
        ClipActions.notify(context, 'Zwischenablage nicht lesbar. Bitte Text manuell hinzufügen.');
      }
    }
    if (!mounted) return;

    // Avoid synchronously laying out an enormous clipboard or serializing
    // megabytes of text into the encrypted sync/index on the UI isolate.
    if (clipboardText != null && clipboardText.length > 200000) {
      ClipActions.notify(context, 'Zwischenablage zu groß (max. 200.000 Zeichen).');
      return;
    }
    final value = clipboardText?.trim();
    if (value == null || value.isEmpty) {
      if (fallbackToChoices) {
        await _showChoices();
      } else {
        // On Android the user already chose the clipboard explicitly. Give
        // them a usable manual-input fallback instead of a blank screen.
        await _textSheet();
      }
      return;
    }

    // Render only a short preview. The complete text is saved unchanged after
    // the user confirms; this keeps rich/long clipboard data cheap to display.
    final preview = value.length > 500 ? '${value.substring(0, 500)}…' : value;
    final choice = await showModalBottomSheet<_AddChoice>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.content_paste_rounded, color: theme.colorScheme.primary),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Zwischenablage gefunden', style: theme.textTheme.titleLarge)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Soll dieser Text zu HomeClip hinzugefügt und mit deinen Geräten synchronisiert werden?',
                  style: theme.textTheme.bodyMedium?.copyWith(color: HomeClipPalette.of(sheetContext).muted),
                ),
                const SizedBox(height: 14),
                GlassSurface(
                  padding: const EdgeInsets.all(14),
                  child: Text(preview, maxLines: 5, overflow: TextOverflow.ellipsis),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  autofocus: true,
                  onPressed: () => Navigator.pop(sheetContext, _AddChoice.clipboard),
                  icon: const Icon(Icons.check_rounded, size: 20),
                  label: const Text('Ja, zur Ablage hinzufügen'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(sheetContext, _AddChoice.other),
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                  label: const Text('Anderen Inhalt auswählen'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text('Abbrechen'),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    if (choice == _AddChoice.clipboard) {
      await _guard(() async {
        await controller.addText(value);
        if (mounted) ClipActions.notify(context, 'Zur Ablage hinzugefügt');
      });
    } else if (choice == _AddChoice.other) {
      await _showChoices();
    }
  }

  Future<void> _showChoices() async {
    final choice = await showModalBottomSheet<Object>(
      context: context,
      // Scroll-controlled + scrollable: on small phones, landscape or with
      // large system font sizes the four tiles no longer fit the default
      // 9/16-height sheet and overflowed at the bottom.
      isScrollControlled: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final palette = HomeClipPalette.of(sheetContext);
        Widget tile(ClipKind kind, String label, String hint) {
          final color = palette.kind(kind);
          return GlassCard(
            highlight: color,
            onTap: () => Navigator.pop(sheetContext, kind),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(kindIcon(kind), color: color, size: 22),
                  ),
                  const SizedBox(height: 12),
                  Text(label, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurface)),
                  const SizedBox(height: 2),
                  Text(hint, style: theme.textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          );
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 14),
                  child: Text('Zur Ablage hinzufügen', style: theme.textTheme.titleLarge),
                ),
                if (theme.platform == TargetPlatform.android) ...[
                  GlassCard(
                    onTap: () => Navigator.pop(sheetContext, _AddChoice.clipboard),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Icon(Icons.content_paste_rounded, color: theme.colorScheme.primary),
                          const SizedBox(width: 12),
                          Expanded(child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Aus Zwischenablage', style: theme.textTheme.titleSmall),
                              Text('Text nach Bestätigung übernehmen', style: theme.textTheme.labelSmall),
                            ],
                          )),
                          const Icon(Icons.chevron_right_rounded),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Row(
                  children: [
                    Expanded(child: tile(ClipKind.text, 'Text', 'Notiz, Link, Code')),
                    const SizedBox(width: 10),
                    Expanded(child: tile(ClipKind.image, 'Fotos', 'Eins oder mehrere')),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: tile(ClipKind.video, 'Videos', 'Große Dateien auf Abruf')),
                    const SizedBox(width: 10),
                    Expanded(child: tile(ClipKind.file, 'Dateien', 'PDF, ZIP, mehrere')),
                  ],
                ),
                const SizedBox(height: 10),
                GlassCard(
                  highlight: palette.fileKind,
                  onTap: () => Navigator.pop(sheetContext, _AddChoice.folder),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: palette.fileKind.withValues(alpha: .15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.folder_zip_rounded, color: palette.fileKind, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Ordner', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurface)),
                              Text('Ganzer Ordner, kommt als ZIP an', style: theme.textTheme.labelSmall),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || choice == null) return;
    if (choice == _AddChoice.clipboard) {
      await _confirmClipboard(fallbackToChoices: false);
    } else if (choice == _AddChoice.folder) {
      await _guard(() async {
        final summary = await controller.pickFolder();
        if (summary != null && mounted) ClipActions.notify(context, summary);
      });
    } else if (choice == ClipKind.text) {
      await _textSheet();
    } else if (choice is ClipKind) {
      await _guard(() async {
        final summary = await controller.pickAndAdd(choice);
        if (summary != null && summary.isNotEmpty && mounted) {
          ClipActions.notify(context, summary);
        }
      });
    }
  }

  Future<void> _textSheet() async {
    final input = TextEditingController();
    try {
      final text = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) {
          final theme = Theme.of(sheetContext);
          void submit() {
            final value = input.text.trim();
            if (value.isNotEmpty) Navigator.pop(sheetContext, value);
          }

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Text hinzufügen', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 14),
                    CallbackShortcuts(
                      bindings: {
                        const SingleActivator(LogicalKeyboardKey.enter, control: true): submit,
                        const SingleActivator(LogicalKeyboardKey.enter, meta: true): submit,
                      },
                      child: TextField(
                        controller: input,
                        autofocus: true,
                        minLines: 4,
                        maxLines: 12,
                        decoration: const InputDecoration(hintText: 'Notiz, Link oder Code …'),
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: submit,
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: Text(_isDesktop ? 'Hinzufügen  (Strg+Enter)' : 'Hinzufügen'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
      if (text != null && mounted) {
        await _guard(() => controller.addText(text));
      }
    } finally {
      input.dispose();
    }
  }

  Future<void> _showPeers() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _PeersSheet(
        controller: controller,
        onDiagnostics: () {
          Navigator.pop(sheetContext);
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => NetworkDiagnosticsScreen(controller: controller),
            ),
          );
        },
      ),
    );
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ClipActions.notify(
          context,
          '$e'.replaceFirst(RegExp(r'^(Bad state|Exception|Unsupported operation): '), ''),
        );
      }
    }
  }
}

enum _AddChoice { clipboard, other, folder }

/// Main action: Geist ink pill (white on black / black on white).
class _AddButton extends StatelessWidget {
  const _AddButton({required this.tooltip, required this.onPressed});
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = scheme.surface;
    return Tooltip(
      message: tooltip,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.onSurface,
          borderRadius: BorderRadius.circular(999),
          // Dark: a faint ring separates the white pill from photos below.
          border: dark ? Border.all(color: Colors.black.withValues(alpha: .6), width: 2) : null,
          boxShadow: dark ? null : AppTheme.lightFloatShadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: const Key('homeclip-add'),
            customBorder: const StadiumBorder(),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 22, 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, color: ink, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    'Hinzufügen',
                    style: TextStyle(color: ink, fontWeight: FontWeight.w500, fontSize: 15, letterSpacing: -0.2),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// List / gallery switch.
class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.gallery, required this.onChanged});
  final bool gallery;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = HomeClipPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    Widget button(bool grid, IconData icon, String tip) {
      final active = grid == gallery;
      return Tooltip(
        message: tip,
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => onChanged(grid),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: active ? scheme.onSurface.withValues(alpha: .10) : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(icon, size: 17, color: active ? scheme.onSurface : palette.muted),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(false, Icons.view_agenda_outlined, 'Liste'),
          button(true, Icons.grid_view_rounded, 'Galerie (Fotos & Videos)'),
        ],
      ),
    );
  }
}

class _PeerPill extends StatelessWidget {
  const _PeerPill({required this.count, required this.starting, required this.onTap});

  final int count;
  final bool starting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    final online = count > 0;
    final color = online ? palette.online : palette.muted;
    final label = starting ? '…' : '$count';
    return Tooltip(
      message: online ? '$count ${count == 1 ? 'Gerät' : 'Geräte'} verbunden' : 'Keine Geräte verbunden',
      child: Material(
        color: palette.card,
        shape: StadiumBorder(side: BorderSide(color: palette.cardBorder)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _StatusDot(color: color),
                const SizedBox(width: 7),
                Icon(Icons.devices_rounded, size: 15, color: theme.colorScheme.onSurface),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: AppTheme.mono(context, size: 13, weight: FontWeight.w500, color: theme.colorScheme.onSurface),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A static peer indicator: connected peers must not keep a 60-fps ticker
/// running permanently on iOS and Windows while the app is idle.
class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 10,
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            boxShadow: [
              BoxShadow(color: color.withValues(alpha: .22), blurRadius: 4),
            ],
          ),
          child: const SizedBox.square(dimension: 7),
        ),
      ),
    );
  }
}

class _DeleteBackground extends StatelessWidget {
  const _DeleteBackground();

  @override
  Widget build(BuildContext context) {
    final danger = HomeClipPalette.of(context).danger;
    return Container(
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 22),
      decoration: BoxDecoration(
        color: danger.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Löschen', style: TextStyle(color: danger, fontWeight: FontWeight.w500)),
          const SizedBox(width: 8),
          Icon(Icons.delete_outline_rounded, color: danger),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.filtered, required this.onReset});

  final bool filtered;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 48),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (filtered)
                Icon(Icons.search_off_rounded, size: 56, color: palette.muted)
              else
                // Geist: the gradient appears only here, large and soft.
                const SizedBox(
                  height: 150,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      BrandMesh(size: 200),
                      HomeClipLogo(size: 88),
                    ],
                  ),
                ),
              const SizedBox(height: 22),
              Text(
                filtered ? 'Keine Treffer.' : 'Deine Ablage ist leer.',
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                filtered
                    ? 'Kein Eintrag passt zu Suche oder Filter.'
                    : 'Nur Inhalte, die du ausdrücklich hinzufügst, werden mit deinen Geräten synchronisiert.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
              ),
              const SizedBox(height: 18),
              if (filtered)
                OutlinedButton.icon(
                  onPressed: onReset,
                  icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
                  label: const Text('Filter zurücksetzen'),
                )
              else
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    const _Hint(icon: Icons.add_rounded, text: 'Hinzufügen antippen'),
                    if (_isDesktop) const _Hint(icon: Icons.keyboard_rounded, text: 'Strg + V'),
                    if (_isDesktop)
                      const _Hint(icon: Icons.mouse_rounded, text: 'Rechtsklick')
                    else
                      const _Hint(icon: Icons.swipe_left_rounded, text: 'Wischen zum Löschen'),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = HomeClipPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: palette.muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: Theme.of(context).textTheme.labelSmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Device overview: every peer with its battery. Pings all devices when it
/// opens and every 30 s while it stays open.
class _PeersSheet extends StatefulWidget {
  const _PeersSheet({required this.controller, required this.onDiagnostics});

  final AppController controller;
  final VoidCallback onDiagnostics;

  @override
  State<_PeersSheet> createState() => _PeersSheetState();
}

class _PeersSheetState extends State<_PeersSheet> {
  static const _interval = Duration(seconds: 30);
  Timer? _timer;
  bool _pinging = false;

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    unawaited(_ping());
    _timer = Timer.periodic(_interval, (_) => unawaited(_ping()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _ping() async {
    if (_pinging) return;
    if (mounted) setState(() => _pinging = true);
    try {
      await controller.pingBatteries().timeout(const Duration(seconds: 8));
    } catch (_) {
      // Offline peers keep their last report (shown with its age).
    } finally {
      if (mounted) setState(() => _pinging = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final theme = Theme.of(context);
        final palette = HomeClipPalette.of(context);
        final peers = controller.peers;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .85),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                    child: Text('Geräte im Heimnetz', style: theme.textTheme.titleLarge),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                    child: Text(controller.networkStatus, style: theme.textTheme.bodySmall),
                  ),
                  _DeviceTile(
                    icon: Icons.smartphone_rounded,
                    iconColor: theme.colorScheme.primary,
                    name: controller.settings?.deviceName ?? 'Dieses Gerät',
                    detail: 'Dieses Gerät',
                    battery: controller.ownBattery,
                  ),
                  for (final peer in peers)
                    _DeviceTile(
                      icon: Icons.devices_rounded,
                      iconColor: palette.online,
                      name: peer.name,
                      detail: '${peer.host}:${peer.port}',
                      battery: controller.batteryOf(peer.deviceId),
                      unsupported: controller.batteryUnsupported(peer.deviceId),
                      waiting: _pinging,
                    ),
                  if (peers.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Text(
                        'Noch keine weiteren Geräte gefunden. Öffne HomeClip auf einem anderen '
                        'Gerät im selben WLAN mit demselben Netzwerkschlüssel.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: widget.onDiagnostics,
                          icon: const Icon(Icons.radar_rounded, size: 18),
                          label: const Text('Diagnose'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _pinging ? null : _ping,
                          icon: _pinging
                              ? const SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.battery_unknown_rounded, size: 18),
                          label: const Text('Jetzt anpingen'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Akkustand wird beim Öffnen und alle 30 s abgefragt. „ca.“ = geschätzt '
                    'aus dem Ladeverlauf (iPhone, Windows).',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.icon,
    required this.iconColor,
    required this.name,
    required this.detail,
    required this.battery,
    this.unsupported = false,
    this.waiting = false,
  });

  final IconData icon;
  final Color iconColor;
  final String name;
  final String detail;
  final BatteryInfo? battery;
  final bool unsupported;
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HomeClipPalette.of(context);
    final info = battery;
    String line;
    if (info != null) {
      line = describeBattery(info);
      final age = DateTime.now().toUtc().difference(info.measuredAt);
      if (age > const Duration(minutes: 2)) {
        line += ' · vor ${age.inMinutes < 60 ? '${age.inMinutes} min' : '${age.inHours} h'}';
      }
    } else if (unsupported) {
      line = 'Akku: ältere HomeClip-Version auf diesem Gerät';
    } else {
      line = waiting ? 'Akku wird abgefragt …' : 'Akkustand unbekannt';
    }
    final level = info?.level;
    final low = level != null && level <= AppController.lowBatteryPercent &&
        info!.state == ChargeState.discharging;
    final color = low
        ? palette.danger
        : (info?.isCharging ?? false) || info?.state == ChargeState.full
            ? palette.online
            : palette.muted;
    return ListTile(
      leading: Icon(icon, color: iconColor),
      title: Text(name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(detail),
          const SizedBox(height: 2),
          Row(
            children: [
              Icon(_batteryIcon(info), size: 16, color: color),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  line,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: low ? palette.danger : null,
                    fontWeight: low ? FontWeight.w700 : null,
                  ),
                ),
              ),
            ],
          ),
          if (level != null) ...[
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: level / 100,
                minHeight: 4,
                color: color == palette.muted ? theme.colorScheme.primary : color,
              ),
            ),
          ],
        ],
      ),
    );
  }

  static IconData _batteryIcon(BatteryInfo? info) {
    if (info == null) return Icons.battery_unknown_rounded;
    switch (info.state) {
      case ChargeState.noBattery:
        return Icons.power_rounded;
      case ChargeState.charging:
        return Icons.battery_charging_full_rounded;
      case ChargeState.full:
        return Icons.battery_full_rounded;
      default:
        break;
    }
    final level = info.level;
    if (level == null) return Icons.battery_unknown_rounded;
    if (level <= AppController.lowBatteryPercent) return Icons.battery_alert_rounded;
    if (level < 30) return Icons.battery_2_bar_rounded;
    if (level < 50) return Icons.battery_3_bar_rounded;
    if (level < 70) return Icons.battery_4_bar_rounded;
    if (level < 90) return Icons.battery_5_bar_rounded;
    return Icons.battery_full_rounded;
  }
}
