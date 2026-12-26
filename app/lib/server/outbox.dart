import 'dart:io';

import '../files/disk_file.dart';
import 'desktop_server.dart';

/// Files that wait to go to the phone, sent one after another.
class Outbox {
  Outbox(this.server, {required this.onChanged, required this.onError});

  final DesktopServer server;
  final void Function() onChanged;
  final void Function(String message) onError;

  final _paths = <String>[];
  bool _running = false;

  bool get busy => _running;

  /// Files that did not start yet.
  int get waiting => _paths.length;

  Future<void> add(Iterable<String> paths) async {
    _paths.addAll(paths);
    onChanged();
    if (_running) return;
    _running = true;
    while (_paths.isNotEmpty) {
      final path = _paths.removeAt(0);
      onChanged();
      try {
        await server.sendFile(await DiskFile.open(path));
      } on FileSystemException {
        onError('Cannot open: $path');
      }
    }
    _running = false;
    onChanged();
  }

  /// Stops the current file and forgets the rest.
  void cancel() {
    _paths.clear();
    server.cancelSend();
  }
}
