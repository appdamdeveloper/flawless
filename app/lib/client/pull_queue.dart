import 'dart:io';

import '../files/disk_file.dart';
import 'connection_session.dart';
import 'file_sender.dart';

/// Uploads what the computer asked for, one file at a time.
class PullQueue {
  PullQueue(this.session, {this.root = '/storage/emulated/0'});

  final ConnectionSession session;
  final String root;

  Future<void> _last = Future.value();
  FileSender? _sender;
  bool _stopped = false;

  void add(String path, [int pull = 0]) {
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty || parts.contains('..')) return;
    _last = _last.then((_) => _send(parts, pull)).catchError((Object _) {});
  }

  void stop() {
    _stopped = true;
    _sender?.cancel();
  }

  Future<void> _send(List<String> parts, int pull) async {
    if (_stopped) return;
    final full = [root, ...parts].join('/');
    if (!await FileSystemEntity.isDirectory(full)) {
      await _sendOne(full, parts.last, pull);
      return;
    }
    // A folder keeps its own name and what is inside it.
    final skip = full.length - parts.last.length;
    await for (final item
        in Directory(full).list(recursive: true, followLinks: false)) {
      final name = item.path.substring(skip);
      if (item is! File || name.split('/').any((p) => p.startsWith('.'))) {
        continue;
      }
      if (!await _sendOne(item.path, name, pull)) return;
    }
  }

  Future<bool> _sendOne(String path, String name, int pull) async {
    if (_stopped) return false;
    final file = await DiskFile.open(path, name: name);
    final sender = _sender = FileSender(
      session.info,
      ip: session.connection?.ip ?? session.lastIp,
      deviceName: session.deviceName,
      pull: pull,
      currentIp: () => session.connection?.ip ?? session.lastIp,
    );
    var ok = false;
    await sender.send(file, (progress) => ok = progress.done);
    _sender = null;
    return ok;
  }
}
