import 'dart:convert';

import 'package:flutter/foundation.dart';

class ReceivedFile {
  ReceivedFile(this.name, this.path, this.time);

  final String name;

  /// Null on the phone, where Android owns the place.
  final String? path;
  final DateTime time;
}

/// Every file that arrived, newest first, kept between runs.
class Received extends ChangeNotifier {
  Received._();

  static final history = Received._();
  static const _most = 200;

  final files = <ReceivedFile>[];
  Future<void> Function(String data)? _write;
  bool _loaded = false;

  /// Set once by each app; tests leave it unset and nothing is stored.
  Future<void> open({
    required Future<String?> Function() read,
    required Future<void> Function(String data) write,
  }) async {
    if (_loaded) return;
    _loaded = true;
    try {
      final saved = jsonDecode(await read() ?? '[]');
      if (saved is List) {
        for (final entry in saved) {
          if (entry case {'name': final String name, 'time': final int time}) {
            files.add(
              ReceivedFile(
                name,
                entry['path'] as String?,
                DateTime.fromMillisecondsSinceEpoch(time),
              ),
            );
          }
        }
      }
    } catch (_) {
      // Damaged or unreadable: start a new list.
    }
    _write = write;
    notifyListeners();
  }

  void add(String name, [String? path]) {
    files.insert(0, ReceivedFile(name, path, DateTime.now()));
    if (files.length > _most) files.removeLast();
    _save();
  }

  /// Forgets the list; the files stay where they are.
  void clear() {
    files.clear();
    _save();
  }

  void _save() {
    notifyListeners();
    _write
        ?.call(
          jsonEncode([
            for (final file in files)
              {
                'name': file.name,
                'path': file.path,
                'time': file.time.millisecondsSinceEpoch,
              },
          ]),
        )
        .catchError((Object _) {});
  }
}
