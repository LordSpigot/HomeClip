import 'dart:async';

import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'screens/setup_screen.dart';
import 'services/app_controller.dart';
import 'services/settings_service.dart';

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
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xFF777AE9),
            brightness: Brightness.light,
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xFF777AE9),
            brightness: Brightness.dark,
          ),
          home: widget.controller.settings == null
              ? SetupScreen(controller: widget.controller)
              : HomeScreen(controller: widget.controller),
        );
      },
    );
  }
}
