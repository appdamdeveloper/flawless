import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'error_log.dart';
import 'ui/scan_page.dart';
import 'ui/server_page.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  logErrors();
  runApp(const FlawlessApp());
}

class FlawlessApp extends StatelessWidget {
  const FlawlessApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flawless',
      // Always dark: the name from the logo is nearly white.
      theme: flawlessTheme(Brightness.dark),
      home: Platform.isWindows ? const ServerPage() : const ScanPage(),
    );
  }
}
