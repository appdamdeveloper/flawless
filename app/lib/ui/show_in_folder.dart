import 'dart:io';

/// Opens Explorer with [file] selected, or [folder] if the file has moved.
Future<void> showInFolder(String file, String folder) async {
  final path = file.replaceAll('/', Platform.pathSeparator);
  try {
    await Process.start(
      'explorer.exe',
      await File(path).exists() ? ['/select,', path] : [folder],
    );
  } on ProcessException {
    // Nothing to show it with.
  }
}
