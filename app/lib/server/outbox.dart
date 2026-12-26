import 'dart:io';

import '../files/disk_file.dart';
import 'desktop_server.dart';
import 'folder_files.dart';

/// Files that wait to go to the phone, sent one after another.
class Outbox {
  Outbox(this.server, {required this.onChanged, required this.onError});

  final DesktopServer server;
  final void Function() onChanged;
  final void Function(String message) onError;

  final _files = <LocalFile>[];
  bool _running = false;

  /// Changes on every cancel.
  int _round = 0;

  bool get busy => _running;

  /// Files that did not start yet.
  int get waiting => _files.length;

  /// Takes files and folders. [into] is a folder in the phone's storage (empty
  /// is the root); without it they go to Downloads/Flawless.
  Future<void> add(Iterable<String> paths, {String? into}) async {
    final added = _round;
    for (final path in paths) {
      final found = await listFiles(
        path,
        onSkipped: (folder) => onError('Cannot read: $folder'),
      );
      if (added != _round) return;
      if (found.isEmpty) onError('No files in: $path');
      // A leading "/" tells the phone the name starts at its storage root.
      _files.addAll([
        for (final file in found)
          if (into == null)
            file
          else
            LocalFile(
              file.path,
              '/${into.isEmpty ? '' : '$into/'}${file.name}',
            ),
      ]);
      onChanged();
    }
    if (_running) return;
    _running = true;
    while (_files.isNotEmpty) {
      final next = _files.removeAt(0);
      final round = _round;
      onChanged();
      final DiskFile file;
      try {
        file = await DiskFile.open(next.path, name: next.name);
      } on FileSystemException {
        onError('Cannot open: ${next.path}');
        continue;
      }
      if (round != _round) {
        await file.close();
        continue;
      }
      // After a failure, the rest would fail too.
      if (!await server.sendFile(file) && round == _round) {
        if (_files.isNotEmpty) {
          onError('Stopped. Files not sent: ${_files.length}');
        }
        _files.clear();
      }
    }
    _running = false;
    onChanged();
  }

  /// Stops the current file and forgets the rest.
  void cancel() {
    _round++;
    _files.clear();
    server.cancelSend();
  }
}
