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

  void add(String path) {
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty || parts.contains('..')) return;
    _last = _last.then((_) => _send(parts)).catchError((Object _) {});
  }

  void stop() {
    _stopped = true;
    _sender?.cancel();
  }

  Future<void> _send(List<String> parts) async {
    if (_stopped) return;
    final full = [root, ...parts].join('/');
    if (!await FileSystemEntity.isDirectory(full)) {
      await _sendOne(full, parts.last);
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
      if (!await _sendOne(item.path, name)) return;
    }
  }

  Future<bool> _sendOne(String path, String name) async {
    if (_stopped) return false;
    final file = await DiskFile.open(path, name: name);
    final sender = _sender = FileSender(
      session.info,
      ip: session.connection?.ip ?? session.lastIp,
      deviceName: session.deviceName,
      currentIp: () => session.connection?.ip ?? session.lastIp,
    );
    var ok = false;
    await sender.send(file, (progress) => ok = progress.done);
    _sender = null;
    return ok;
  }
}
