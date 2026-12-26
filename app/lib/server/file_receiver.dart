import 'dart:io';

import '../files/transfer_progress.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';

/// Writes one incoming file. It is saved as "name.part" until it is complete.
class FileReceiver {
  FileReceiver(this.folder, {this.onProgress});

  final Directory folder;
  final void Function(TransferProgress progress)? onProgress;

  final _watch = Stopwatch();
  String _name = '';
  int _size = 0;
  int _bytes = 0;
  File? _part;
  RandomAccessFile? _file;
  bool _offered = false;
  bool _finished = false;

  /// File operations must run one at a time.
  Future<void> _queue = Future.value();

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
        _name = safeName(message.name);
        _size = message.size;
        _watch.start();
        await folder.create(recursive: true);
        final part = _freeFile('$_name.part');
        _part = part;
        _file = await part.open(mode: FileMode.write);
        _report();
      } else if (message is FileChunk && _file != null) {
        if (_bytes + message.data.length > _size) {
          throw const ProtocolException('more data than offered');
        }
        await _file!.writeFrom(message.data);
        _bytes += message.data.length;
        _report();
      } else {
        throw const ProtocolException('unexpected message');
      }
      if (_bytes < _size) return null;

      await _file!.close();
      _file = null;
      final saved = _freeFile(_name);
      await _part!.rename(saved.path);
      _name = saved.uri.pathSegments.last;
      _finished = true;
      _report(done: true);
      return const FileResult(true);
    } on FileSystemException {
      await _fail('Cannot save the file. Check the free disk space.');
      return const FileResult(false);
    }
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

  void _report({bool done = false, String? error}) => onProgress?.call(
        TransferProgress(
          name: _name,
          size: _size,
          bytes: _bytes,
          elapsed: _watch.elapsed,
          done: done,
          error: error,
        ),
      );

  /// Adds (1), (2)… instead of replacing an existing file.
  File _freeFile(String name) {
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    final extension = dot > 0 ? name.substring(dot) : '';
    var file = File('${folder.path}${Platform.pathSeparator}$name');
    for (var i = 1; file.existsSync(); i++) {
      file = File(
        '${folder.path}${Platform.pathSeparator}$base ($i)$extension',
      );
    }
    return file;
  }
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
