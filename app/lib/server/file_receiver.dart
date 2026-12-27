import 'dart:io';

import '../files/file_hash.dart';
import '../files/lanes.dart';
import '../files/transfer_progress.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';

/// Writes one incoming file. It is saved as "name.part" until it is complete.
class FileReceiver {
  FileReceiver(this.folder, {this.onProgress, this.folderFor});

  /// Another folder for a file that answers a pull, or null.
  final Directory? Function(int pull)? folderFor;

  final Directory folder;
  final void Function(TransferProgress progress)? onProgress;

  final _watch = Stopwatch();
  final _hash = FileHash();
  String _name = '';
  List<String> _parts = const ['file'];

  /// The receive folder, or a folder inside it.
  late Directory _target;
  int _size = 0;
  int _bytes = 0;
  File? _part;
  RandomAccessFile? _file;
  bool _offered = false;
  bool _finished = false;

  /// File operations must run one at a time.
  Future<void> _queue = Future.value();

  bool _saved = false;
  final _order = Reorder();

  /// Can arrive before the last chunks, which use other connections.
  String? _digest;

  int get bytes => _bytes;
  bool get finished => _finished;
  bool get saved => _saved;

  /// Shows that the transfer waits for the phone to return.
  Future<void> pause() => _queue = _queue.then((_) {
        if (_offered && !_finished) _report(waiting: true);
      });

  /// Returns the answer for the phone when the transfer ends, else null.
  Future<FileResult?> add(Message message) {
    final result = _queue.then((_) => _handle(message));
    _queue = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  /// Deletes the partial file if the transfer did not finish.
  Future<void> abort() => _queue = _queue.then((_) async {
        if (_offered && !_finished) await _fail('The transfer stopped.');
      });

  Future<FileResult?> _handle(Message message) async {
    if (_finished) return null;
    try {
      if (message is FileOffer && !_offered) {
        _offered = true;
        _parts = safeParts(message.name);
        _name = _parts.join('/');
        _size = message.size;
        _watch.start();
        _target = Directory(
          [
            (folderFor?.call(message.pull) ?? folder).path,
            ..._parts.take(_parts.length - 1),
          ]
              .join(Platform.pathSeparator),
        );
        await _target.create(recursive: true);
        final part = freeFile(_target, '${_parts.last}.part');
        _part = part;
        _file = await part.open(mode: FileMode.write);
        _report();
      } else if (message is FileOffer &&
          safeParts(message.name).join('/') == _name &&
          message.size == _size) {
        // The same upload again, on a new connection.
        _digest = null;
        _report();
      } else if (message is FileResult && !message.ok) {
        await _fail('Cancelled by the sender.');
        return const FileResult(false);
      } else if (message is FileChunk && _file != null) {
        for (final data in _order.add(message.offset, message.data, _bytes)) {
          if (_bytes + data.length > _size) {
            throw const ProtocolException('more data than offered');
          }
          final writing = _file!.writeFrom(data);
          _hash.add(data);
          await writing;
          _bytes += data.length;
          _report();
        }
        if (_digest != null && _bytes == _size) return await _save(_digest!);
      } else if (message is FileDigest && _file != null && _digest == null) {
        _digest = message.digest;
        if (_bytes == _size) return await _save(message.digest);
      } else {
        throw const ProtocolException('unexpected message');
      }
      return null;
    } on FileSystemException {
      await _fail('Cannot save the file. Check the free disk space.');
      return const FileResult(false);
    }
  }

  /// Keeps the file only if it is the same as the one that was sent.
  Future<FileResult> _save(String digest) async {
    if (digest != _hash.close()) {
      await _fail('The file arrived damaged. Send it again.');
      return const FileResult(false);
    }
    await _file!.close();
    _file = null;
    final saved = freeFile(_target, _parts.last);
    await _part!.rename(saved.path);
    _name = [
      ..._parts.take(_parts.length - 1),
      saved.uri.pathSegments.last,
    ].join('/');
    _finished = true;
    _saved = true;
    _report(done: true, path: saved.path);
    return const FileResult(true);
  }

  Future<void> _fail(String error) async {
    _finished = true;
    try {
      await _file?.close();
      await _part?.delete();
    } on FileSystemException {
      // The partial file stays; nothing else can be done.
    }
    _file = null;
    _report(error: error);
  }

  void _report({
    bool done = false,
    bool waiting = false,
    String? error,
    String? path,
  }) =>
      onProgress?.call(
        TransferProgress(
          name: _name,
          size: _size,
          bytes: _bytes,
          elapsed: _watch.elapsed,
          done: done,
          waiting: waiting,
          error: error,
          path: path,
        ),
      );
}

/// Adds (1), (2)… instead of replacing an existing file.
File freeFile(Directory folder, String name) {
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  final extension = dot > 0 ? name.substring(dot) : '';
  var file = File('${folder.path}${Platform.pathSeparator}$name');
  for (var i = 1; file.existsSync(); i++) {
    file = File('${folder.path}${Platform.pathSeparator}$base ($i)$extension');
  }
  return file;
}

/// Splits "folder/sub/file" and makes every part safe, so the file always
/// stays inside the receive folder.
List<String> safeParts(String path) {
  final parts = [
    for (final part in path.split('/'))
      if (part.isNotEmpty) safeName(part),
  ];
  return parts.isEmpty ? ['file'] : parts;
}

/// Removes what Windows does not allow, including any folder part.
String safeName(String name) {
  var safe = name
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
      .replaceAll(RegExp(r'[. ]+$'), '');
  if (safe.length > 150) safe = safe.substring(safe.length - 150);
  final reserved = RegExp(
    r'^(con|prn|aux|nul|com\d|lpt\d)(\.|$)',
    caseSensitive: false,
  );
  if (safe.isEmpty) return 'file';
  return reserved.hasMatch(safe) ? '_$safe' : safe;
}

/// Downloads\Flawless. Stage 11 lets the user choose another folder.
Directory defaultReceiveFolder() {
  final home = Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      Directory.current.path;
  final s = Platform.pathSeparator;
  return Directory('$home${s}Downloads${s}Flawless');
}
