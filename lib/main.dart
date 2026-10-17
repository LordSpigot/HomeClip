import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/home_screen.dart';
import 'screens/setup_screen.dart';
import 'services/app_controller.dart';
import 'services/settings_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) {
    // Android 15+ enforces edge-to-edge for apps targeting SDK 35+. Opt in on
    // every version so status/navigation bars look identical (transparent,
    // see AppTheme.overlayFor) and Scaffold/SafeArea handle the insets.
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  }
  final controller = AppController(SettingsService());
  await controller.initialize();
  runApp(HomeClipApp(controller: controller));

  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(controller.startNetworkingAfterUi());
  });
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
