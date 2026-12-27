import 'dart:convert';
import 'dart:io';

import 'identity.dart';

/// The phone folders that were opened lately, newest first.
class QuickAccess {
  QuickAccess([File? file])
    : file =
          file ??
          File(
            '${Identity.defaultFile().parent.path}'
            '${Platform.pathSeparator}quick_access.json',
          );

  static const _most = 8;

  final File file;
  late final List<String> folders = _load();

  List<String> _load() {
    try {
      final saved = jsonDecode(file.readAsStringSync());
      if (saved is List) return saved.whereType<String>().take(_most).toList();
    } on FileSystemException {
      // Nothing saved yet.
    } on FormatException {
      // Damaged: start again.
    }
    return [];
  }

  void add(String folder) {
    if (folder.isEmpty) return;
    folders
      ..remove(folder)
      ..insert(0, folder);
    if (folders.length > _most) folders.removeLast();
    _save();
  }

  void remove(String folder) {
    folders.remove(folder);
    _save();
  }

  void _save() {
    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(jsonEncode(folders));
    } on FileSystemException {
      // Kept until the window is closed.
    }
  }
}
