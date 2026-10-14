import 'dart:async';

import 'package:flutter/material.dart';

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
  // Built once: the controller notifies often (sync/peer updates).
  final _lightTheme = AppTheme.light();
  final _darkTheme = AppTheme.dark();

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
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.controller.resumeNetworking());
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
          themeAnimationDuration: const Duration(milliseconds: 320),
          themeAnimationCurve: Curves.easeOutCubic,
          home: AnimatedSwitcher(
            duration: const Duration(milliseconds: 380),
            switchInCurve: Curves.easeOutCubic,
            child: widget.controller.settings == null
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
      },
    );
  }
}
