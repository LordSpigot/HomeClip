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

  // iOS Local Network privacy must be triggered while the app is foregrounded.
  // Waiting until the first frame also prevents Bonjour startup from delaying
  // or interfering with application launch.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(controller.startNetworkingAfterUi());
  });
}

class HomeClipApp extends StatelessWidget {
  const HomeClipApp({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'HomeClip',
          themeMode: controller.themeMode,
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: Colors.indigo,
            brightness: Brightness.light,
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: Colors.indigo,
            brightness: Brightness.dark,
          ),
          home: controller.settings == null
              ? SetupScreen(controller: controller)
              : HomeScreen(controller: controller),
        );
      },
    );
  }
}
