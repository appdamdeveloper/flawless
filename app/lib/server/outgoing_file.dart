import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../files/file_hash.dart';
import '../files/file_source.dart';
import '../files/lanes.dart';
import '../files/resume.dart';
import '../files/transfer_progress.dart';
import '../protocol/messages.dart';

/// One file that waits for the phone, then goes to it. If the link drops,
/// the phone asks again and the file continues from where it stopped.
class OutgoingFile {
  OutgoingFile(
    this.source, {
    this.onProgress,
    this.resumeWindow = defaultResumeWindow,
  });

  final FileSource source;
  final void Function(TransferProgress progress)? onProgress;
  final Duration resumeWindow;

  final _watch = Stopwatch();
  final _done = Completer<void>();
  int _sent = 0;
  bool _finished = false;
  bool _used = false;

  /// The connection that gets the file now.
  Socket? _socket;
  Timer? _expiry;

  /// The extra connections of the current attempt.
  List<Socket> _lanes = const [];
  Completer<void>? _go;

  /// Attempts run one at a time, because they share [source].
  Future<void> _running = Future.value();

  /// Completes when the transfer ends, with or without success.
  Future<void> get done => _done.future;

  bool get started => _watch.isRunning;
  bool get finished => _finished;

  /// Sends the file from [offset]. Replaces an earlier connection.
  Future<void> send(Socket socket, int offset) {
    _socket?.destroy();
    _socket = socket;
    _expiry?.cancel();
    _closeLanes();
    final go = _go = Completer<void>();
    _watch.start();
    return _running = _running.then((_) => _send(socket, offset, go));
  }

  /// The phone is ready, with these extra connections.
  void go(Socket socket, List<Socket> lanes) {
    final waiting = _go;
    if (_finished || _socket != socket || waiting == null ||
        waiting.isCompleted) {
      for (final lane in lanes) {
        lane.destroy();
      }
      return;
    }
    _lanes = lanes;
    waiting.complete();
  }

  void _closeLanes() {
    for (final lane in _lanes) {
      lane.destroy();
    }
    _lanes = const [];
    // Frees an attempt that still waits; it sees that it is not current.
    if (_go?.isCompleted == false) _go!.complete();
  }

  /// The connection ended: wait for the phone to ask again.
  void lost(Socket socket) {
    if (_finished || _socket != socket) return;
    _socket = null;
    _closeLanes();
    _report(waiting: true);
    _expiry = Timer(resumeWindow, () => _finish('The connection was lost.'));
  }

  /// The phone says whether it saved the file.
  void answer(bool ok) => _finish(
        ok ? null : 'The other device cancelled or could not save the file.',
      );

  Future<void> stop(String reason) async {
    if (_finished) return;
    _socket?.destroy();
    _finish(reason);
    await done;
  }

  Future<void> _send(Socket socket, int offset, Completer<void> go) async {
    bool current() => !_finished && _socket == socket;
    Future<void> write(Message message) async {
      socket.add(message.toFrame().encode());
      await socket.flush().timeout(stallTimeout);
    }

    try {
      if (!current()) return;
      _sent = offset;
      _report();
      await write(FileOffer(name: source.name, size: source.size));
      await go.future.timeout(stallTimeout);
      if (!current()) return;
      if (_used) await source.rewind();
      _used = true;
      final hash = FileHash();
      final complete = await skipSent(
        source,
        offset,
        hash,
        () => write(FileChunk(Uint8List(0))),
      );
      if (!complete) return _finish('Cannot read the whole file.');
      final writer = LaneWriter([socket, ..._lanes]);
      var position = offset;
      while (position < source.size && current()) {
        final chunk = await source.read(laneChunkSize);
        if (chunk.isEmpty) return _finish('Cannot read the whole file.');
        if (!current()) return;
        final length = chunk.length;
        await writer.send(FileChunk(chunk, position), () {
          if (!current()) return;
          _sent += length;
          _report();
        });
        // Hashed while the chunk is on its way.
        hash.add(chunk);
        position += length;
      }
      await writer.drain();
      if (current()) await write(FileDigest(hash.close()));
    } on FileSystemException {
      _finish('Cannot read the whole file.');
    } catch (_) {
      // The network failed, or the socket was closed while writing.
      lost(socket);
      socket.destroy();
    }
  }

  void _finish(String? error) {
    if (_finished) return;
    _finished = true;
    _expiry?.cancel();
    _closeLanes();
    _report(done: error == null, error: error);
    // Closed after the running attempt has stopped reading.
    _running.then((_) => source.close()).then(
          (_) => _done.complete(),
          onError: (Object _) => _done.complete(),
        );
  }

  void _report({bool done = false, bool waiting = false, String? error}) =>
      onProgress?.call(
        TransferProgress(
          name: source.name,
          size: source.size,
          bytes: _sent,
          elapsed: _watch.elapsed,
          done: done,
          waiting: waiting,
          error: error,
        ),
      );
}
