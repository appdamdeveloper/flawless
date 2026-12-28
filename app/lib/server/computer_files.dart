import 'dart:io';
import 'dart:typed_data';

import '../protocol/messages.dart';

const _most = 3000;

/// Lets the phone see and control this screen, only while [allowed].
class ComputerScreen {
  /// Off at every start; only the user of this computer turns it on.
  bool allowed = false;

  DateTime? _shown;

  /// True while a phone shows this screen.
  bool get watched {
    final shown = _shown;
    return shown != null &&
        DateTime.now().difference(shown) < const Duration(seconds: 3);
  }

  Future<Uint8List?> Function(bool key)? capture;
  void Function(RemoteInput input)? control;

  /// Empty when it is not allowed or there is nothing to show.
  Future<Uint8List> shot({bool key = false}) async {
    if (!allowed) return Uint8List(0);
    _shown = DateTime.now();
    try {
      return await capture?.call(key) ?? Uint8List(0);
    } catch (_) {
      return Uint8List(0);
    }
  }

  void input(RemoteInput input) {
    if (allowed && input.points.length >= 2) control?.call(input);
  }
}

/// Lets the phone look into this computer's folders, only while [allowed].
class ComputerFiles {
  /// Off at every start; only the user of this computer turns it on.
  bool allowed = false;

  /// Sends a file or a folder to the phone.
  void Function(String path)? send;

  Future<ListResult> list(ListRequest request) async {
    if (!allowed) {
      return ListResult(
        request.id,
        const [],
        'On the computer, turn on "Let the phone browse this computer".',
      );
    }
    try {
      final entries = request.path.isEmpty
          ? await _roots()
          : await _folder(request.path);
      return ListResult(request.id, entries);
    } on FileSystemException {
      return ListResult(request.id, const [], 'Cannot read this folder.');
    }
  }

  void pull(String path) {
    if (allowed && path.isNotEmpty) send?.call(path);
  }

  /// The usual folders, then every drive.
  Future<List<PhoneEntry>> _roots() async {
    final home = Platform.environment['USERPROFILE'];
    return [
      if (home != null)
        for (final name in const [
          'Desktop',
          'Downloads',
          'Documents',
          'Pictures',
        ])
          if (await Directory('$home\\$name').exists())
            PhoneEntry('$home\\$name', isFolder: true),
      for (var letter = 65; letter <= 90; letter++)
        if (await Directory('${String.fromCharCode(letter)}:\\').exists())
          PhoneEntry('${String.fromCharCode(letter)}:', isFolder: true),
    ];
  }

  Future<List<PhoneEntry>> _folder(String path) async {
    final folder = Directory(path.endsWith(':') ? '$path\\' : path);
    final entries = <PhoneEntry>[];
    await for (final item in folder.list(followLinks: false)) {
      final name = item.path.split(RegExp(r'[\\/]')).last;
      if (item is Directory) {
        entries.add(PhoneEntry(name, isFolder: true));
      } else if (item is File) {
        try {
          entries.add(
            PhoneEntry(name, isFolder: false, size: await item.length()),
          );
        } on FileSystemException {
          // Locked by Windows: leave it out.
        }
      }
      if (entries.length >= _most) break;
    }
    entries.sort(
      (a, b) => a.isFolder == b.isFolder
          ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
          : (a.isFolder ? -1 : 1),
    );
    return entries;
  }
}
