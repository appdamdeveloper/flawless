import 'dart:io';

import 'file_receiver.dart';

/// Remembers the receive folder between runs, in a small text file.
class Settings {
  Settings([File? file]) : file = file ?? _defaultFile();

  final File file;

  Directory loadReceiveFolder() {
    try {
      final path = file.readAsStringSync().trim();
      if (path.isNotEmpty && Directory(path).existsSync()) {
        return Directory(path);
      }
    } on FileSystemException {
      // Nothing saved yet.
    } on FormatException {
      // A damaged file: use the default.
    }
    return defaultReceiveFolder();
  }

  void saveReceiveFolder(Directory folder) {
    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(folder.path);
    } on FileSystemException {
      // The choice still works until the app is closed.
    }
  }

  static File _defaultFile() {
    final base =
        Platform.environment['APPDATA'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    final s = Platform.pathSeparator;
    return File('$base${s}Flawless${s}receive_folder.txt');
  }
}
