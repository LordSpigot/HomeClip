import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/home_screen.dart';
import 'screens/setup_screen.dart';
import 'services/app_controller.dart';
import 'services/desktop_service.dart';
import 'services/settings_service.dart';
import 'theme/app_theme.dart';
import 'version.dart';
import 'widgets/homeclip_logo.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  startedHidden = args.contains(DesktopService.startMinimizedArg);
  // Windows: "X" hides to the notification area instead of quitting.
  try {
    await DesktopService.ensureInitialized()
        .timeout(const Duration(seconds: 3));
  } catch (_) {}
  // Draw Flutter's first frame immediately. Until 0.7.0 all start-up work ran
  // before runApp(), so any hang there left Android's native splash (just the
  // logo) on screen forever without any hint what was wrong.
  runApp(const HomeClipBootstrap());
}

/// Windows autostart: started with "--minimized", only the tray symbol shows.
bool startedHidden = false;

/// Shows a start screen, initialises the app step by step and reports which
/// step fails or hangs instead of freezing on the splash logo.
class HomeClipBootstrap extends StatefulWidget {
  const HomeClipBootstrap({super.key});

  @override
  State<HomeClipBootstrap> createState() => _HomeClipBootstrapState();
}

class _HomeClipBootstrapState extends State<HomeClipBootstrap> {
  final _controller = AppController(SettingsService());
  String _step = 'Starte HomeClip';
  bool _ready = false;
  bool _slow = false;
  Object? _error;
  StackTrace? _stack;
  Timer? _slowTimer;

  @override
  void initState() {
    super.initState();
    // Only show the progress text if start-up is noticeably slow.
    _slowTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _slow = true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      await _controller
          .initialize(onStep: (step) {
            if (mounted) setState(() => _step = step);
          })
          .timeout(
            const Duration(seconds: 20),
            onTimeout: () => throw TimeoutException(
              'Start hängt seit 20 s bei: $_step',
            ),
          );
    } catch (error, stack) {
      _slowTimer?.cancel();
      if (mounted) {
        setState(() {
          _error = error;
          _stack = stack;
        });
      }
      return;
    }
    _slowTimer?.cancel();
    if (!mounted) return;
    setState(() => _ready = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (Platform.isAndroid) {
        // Android 15+ enforces edge-to-edge for apps targeting SDK 35+. Opt in
        // on every version (after the first real frame) so system bars look
        // identical; Scaffold/SafeArea handle the insets.
        unawaited(
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)
              .catchError((Object _) {}),
        );
      }
      unawaited(_controller.startNetworkingAfterUi());
      unawaited(_controller
          .startDesktop(startedHidden: startedHidden)
          .catchError((Object _) {}));
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return HomeClipApp(controller: _controller);
    if (_error != null) {
      return StartupErrorApp(error: _error!, stack: _stack!, step: _step);
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'HomeClip',
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const HomeClipLogo(size: 112),
                const SizedBox(height: 28),
                AnimatedOpacity(
                  opacity: _slow ? 1 : 0,
                  duration: const Duration(milliseconds: 250),
                  child: Column(
                    children: [
                      const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      ),
                      const SizedBox(height: 14),
                      Text('$_step …', style: Theme.of(context).textTheme.bodySmall),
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
}

/// Shown instead of a frozen splash screen when start-up fails.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({
    super.key,
    required this.error,
    required this.stack,
    required this.step,
  });

  final Object error;
  final StackTrace stack;
  final String step;

  @override
  Widget build(BuildContext context) {
    final details = 'HomeClip $appVersion – Startfehler\n'
        'Plattform: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}\n'
        'Schritt: $step\n$error\n\n$stack';
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'HomeClip',
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: Builder(
        builder: (context) => Scaffold(
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 48,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text(
                  'HomeClip konnte nicht starten',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Bitte die Fehlerdetails kopieren und weitergeben. '
                  'Deine Einträge wurden nicht verändert.',
                ),
                const SizedBox(height: 16),
                SelectableText('Schritt: $step'),
                const SizedBox(height: 6),
                SelectableText(
                  '$error',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: details));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Fehlerdetails kopiert')),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('Fehlerdetails kopieren'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class HomeClipApp extends StatefulWidget {
  const HomeClipApp({super.key, required this.controller});
  final AppController controller;

  @override
  State<HomeClipApp> createState() => _HomeClipAppState();
}

class _HomeClipAppState extends State<HomeClipApp>
    with WidgetsBindingObserver {
  // Built once: the controller notifies often (sync/peer updates).
  final _lightTheme = AppTheme.light();
  final _darkTheme = AppTheme.dark();

  // The app shell only depends on these two values. Rebuilding MaterialApp
  // (and with it every route) on each network event was the main source of
  // idle CPU load; screens listen to the controller themselves.
  late ThemeMode _themeMode;
  late bool _configured;

  @override
  void initState() {
    super.initState();
    _themeMode = widget.controller.themeMode;
    _configured = widget.controller.settings != null;
    widget.controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onControllerChanged() {
    final themeMode = widget.controller.themeMode;
    final configured = widget.controller.settings != null;
    if (themeMode != _themeMode || configured != _configured) {
      setState(() {
        _themeMode = themeMode;
        _configured = configured;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(widget.controller.resumeNetworking());
      case AppLifecycleState.paused:
        widget.controller.pauseNetworking();
      case AppLifecycleState.detached:
        // App is closing: shut the web server down with it.
        unawaited(widget.controller.shutdown());
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'HomeClip',
      themeMode: _themeMode,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeAnimationDuration: const Duration(milliseconds: 320),
      themeAnimationCurve: Curves.easeOutCubic,
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        switchInCurve: Curves.easeOutCubic,
        child: !_configured
            ? SetupScreen(
                key: const ValueKey('setup'),
                controller: widget.controller,
              )
            : HomeScreen(
                key: const ValueKey('home'),
                controller: widget.controller,
              ),
      ),
    );
  }
}
