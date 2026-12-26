import 'dart:async';
import 'dart:io';

import '../files/file_hash.dart';
import '../files/file_source.dart';
import '../files/transfer_progress.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';

/// One file that waits for the phone, then goes to it.
class OutgoingFile {
  OutgoingFile(this.source, {this.onProgress});

  static const int chunkSize = 1024 * 1024;
  static const _timeout = Duration(seconds: 30);

  final FileSource source;
  final void Function(TransferProgress progress)? onProgress;

  final _watch = Stopwatch();
  final _answer = Completer<bool>();
  final _done = Completer<void>();
  int _sent = 0;
  String? _stopReason;

  /// Completes when the transfer ends, with or without success.
  Future<void> get done => _done.future;

  bool get started => _watch.isRunning;

  /// The phone says whether it saved the file.
  void answer(bool ok) {
    if (!_answer.isCompleted) _answer.complete(ok);
  }

  /// Ends the transfer. Does nothing after the phone has answered.
  Future<void> stop(String reason) async {
    if (_answer.isCompleted || _stopReason != null) return;
    _stopReason = reason;
    _answer.complete(false);
    // A running transfer ends itself.
    if (!started) await _finish(reason);
  }

  Future<void> send(Socket socket) async {
    _watch.start();
    String? error;
    try {
      _report();
      socket.add(
        FileOffer(name: source.name, size: source.size).toFrame().encode(),
      );
      final hash = FileHash();
      while (_sent < source.size && !_answer.isCompleted) {
        final chunk = await source.read(chunkSize);
        if (chunk.isEmpty) {
          error = 'Cannot read the whole file.';
          break;
        }
        if (_answer.isCompleted) break;
        socket.add(FileChunk(chunk).toFrame().encode());
        // Hashed while the chunk is on its way.
        hash.add(chunk);
        // Waiting here keeps only one chunk in memory.
        await socket.flush().timeout(_timeout);
        _sent += chunk.length;
        _report();
      }
      if (error == null && !_answer.isCompleted) {
        socket.add(FileDigest(hash.close()).toFrame().encode());
      }
      if (error == null && !await _answer.future.timeout(_timeout)) {
        error = 'The phone could not save the file.';
      }
    } on Exception {
      error = 'The connection was lost.';
    }
    await _finish(_stopReason ?? error);
  }

  Future<void> _finish(String? error) async {
    if (_done.isCompleted) return;
    _done.complete();
    _report(done: error == null, error: error);
    try {
      await source.close();
    } on Exception {
      // Nothing to do: the transfer already has its result.
    }
  }

  void _report({bool done = false, String? error}) => onProgress?.call(
        TransferProgress(
          name: source.name,
          size: source.size,
          bytes: _sent,
          elapsed: _watch.elapsed,
          done: done,
          error: error,
        ),
      );
}
