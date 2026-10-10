import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/home_screen.dart';
import 'screens/setup_screen.dart';
import 'services/app_controller.dart';
import 'services/settings_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
  final ThemeData _lightTheme = AppTheme.light();
  final ThemeData _darkTheme = AppTheme.dark();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(widget.controller.resumeNetworking());
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        widget.controller.appBackgrounded();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'HomeClip',
          themeMode: widget.controller.themeMode,
          theme: _lightTheme,
          darkTheme: _darkTheme,
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: AppTheme.overlayFor(Theme.of(context).brightness),
            child: child ?? const SizedBox.shrink(),
          ),
          home: widget.controller.settings == null
              ? SetupScreen(controller: widget.controller)
              : HomeScreen(controller: widget.controller),
        );
      },
    );
  }
}
