import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'ui/server_page.dart';

void main() {
  runApp(const FlawlessApp());
}

class FlawlessApp extends StatelessWidget {
  const FlawlessApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flawless',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
      ),
      home: Platform.isWindows
          ? const ServerPage()
          : const Scaffold(
              body: Center(child: Text('Flawless — QR scanning comes in step 6')),
            ),
    );
  }
}
