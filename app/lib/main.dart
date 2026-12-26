import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'error_log.dart';
import 'ui/scan_page.dart';
import 'ui/server_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  logErrors();
  runApp(const FlawlessApp());
}

class FlawlessApp extends StatelessWidget {
  const FlawlessApp({super.key});

  static ThemeData _theme(Brightness brightness) {
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF533DC4),
        brightness: brightness,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flawless',
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: Platform.isWindows ? const ServerPage() : const ScanPage(),
    );
  }
}
