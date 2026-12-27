import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../files/file_hash.dart';
import '../files/file_sink.dart';
import '../files/lanes.dart';
import '../files/resume.dart';
import '../files/transfer_progress.dart';
import '../files/received.dart';
import '../files/transfers.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import '../server/pairing.dart';
import 'lanes_client.dart';
import 'mobile_client.dart';

/// Downloads one file from the computer. If the link drops, it connects again
/// and asks for the rest.
class FileDownloader {
  FileDownloader(
    this.info, {
    required this.ip,
    required this.deviceName,
    this.currentIp,
    this.retryDelay = const Duration(seconds: 2),
    this.giveUpAfter = defaultResumeWindow,
  });

  final PairingInfo info;
  final String ip;

  /// The address can change after a reconnect.
  final String Function()? currentIp;
  final String deviceName;
  final Duration retryDelay;
  final Duration giveUpAfter;

  final _stop = Completer<void>();
  SecureSocket? _socket;
  final _lanes = <SecureSocket>[];
  final _order = Reorder();

  void Function(TransferProgress progress)? _onProgress;
  final _watch = Stopwatch();

  /// Time since the last progress.
  final _stalled = Stopwatch();
  final _hash = FileHash();
  String _name = 'File';
  int _size = 0;
  int _received = 0;
  bool _created = false;
  bool _saved = false;

  bool get _cancelled => _stop.isCompleted;

  void cancel() {
    if (_cancelled) return;
    _stop.complete();
    final socket = _socket;
    if (socket == null) return;
    try {
      // Tells the computer not to wait for us.
      socket.add(const FileResult(false).toFrame().encode());
      socket
          .flush()
          .timeout(const Duration(seconds: 2))
          .then((_) {}, onError: (Object _) {})
          .whenComplete(socket.destroy);
    } on StateError {
      socket.destroy();
    }
  }

  /// Reports the result in the last [TransferProgress].
  Future<void> receive(
    int id,
    FileSink sink,
    void Function(TransferProgress progress) onProgress,
  ) async {
    _onProgress = onProgress;
    _watch.start();
    _stalled.start();
    Transfers.begin();
    try {
      while (!_cancelled) {
        try {
          final error = await _attempt(id, sink);
          if (error != null) {
            _report(error: _cancelled ? 'Cancelled.' : error);
          }
          return;
        } on PlatformException {
          return _report(error: 'Cannot save the file.');
        } on FileSystemException {
          return _report(error: 'Cannot save the file.');
        } on Exception {
          if (_saved) return;
          _socket?.destroy();
          _socket = null;
          _closeLanes();
          if (_cancelled) break;
          if (_stalled.elapsed >= giveUpAfter) {
            return _report(error: 'The connection was lost.');
          }
          _report(waiting: true);
          await Future.any([Future<void>.delayed(retryDelay), _stop.future]);
        }
      }
      _report(error: 'Cancelled.');
    } finally {
      Transfers.end();
      // A cancel closes the socket itself, after its message is sent.
      if (!_cancelled) _socket?.destroy();
      _closeLanes();
      if (!_saved) {
        try {
          await sink.discard();
        } on Exception {
          // Nothing to do: the transfer already has its result.
        }
      }
    }
  }

  void _closeLanes() {
    for (final lane in _lanes) {
      lane.destroy();
    }
    _lanes.clear();
  }

  /// One attempt. Returns null when the file is saved, else why not.
  /// Throws when the link fails.
  Future<String?> _attempt(int id, FileSink sink) async {
    final address = currentIp?.call() ?? ip;
    final socket = await MobileConnection.secureSocket(address, info);
    if (_cancelled) {
      socket.destroy();
      return 'Cancelled.';
    }
    _socket = socket;
    socket.done.then((_) {}, onError: (Object _) {});
    final inbox = Inbox()..add(socket);
    final replies = StreamIterator<Message>(inbox.stream);
    Future<Message> next() async {
      if (await replies.moveNext().timeout(stallTimeout)) {
        return replies.current;
      }
      throw const SocketException('closed');
    }

    void write(Message message) => socket.add(message.toFrame().encode());

    write(
      Hello(
        token: info.token,
        deviceName: deviceName,
        channel: ChannelKind.files,
      ),
    );
    if (await next() is! Welcome) return 'The computer refused the connection.';
    write(FileRequest(id, _received));
    final offer = await next();
    if (offer is Reject) return 'The file is no longer available.';
    if (offer is! FileOffer) throw const ProtocolException('no offer');
    if (!_created) {
      _name = offer.name;
      _size = offer.size;
      _report();
      await sink.create(_name);
      _created = true;
    } else if (offer.size != _size) {
      return 'The file changed. Send it again.';
    }
    final key = newToken();
    if (worthLanes(_size - _received)) {
      await openLanes(address, info, deviceName, key, _lanes);
      for (final lane in _lanes) {
        inbox.add(lane, extra: true);
      }
    }
    write(FileGo(key, _lanes.length));
    FileDigest? digest;
    // The digest can arrive before the last chunks of the other connections.
    while (_received < _size || digest == null) {
      final message = await next();
      if (message is FileDigest) {
        digest = message;
        continue;
      }
      if (message is! FileChunk) return 'The transfer stopped.';
      for (final data in _order.add(message.offset, message.data, _received)) {
        if (_received + data.length > _size) return 'The transfer stopped.';
        final writing = sink.write(data);
        _hash.add(data);
        await writing;
        _received += data.length;
        _stalled.reset();
        _report();
      }
    }
    if (digest.digest != _hash.close()) {
      _report(error: 'The file arrived damaged. Send it again.');
      write(const FileResult(false));
      await _close(socket, replies);
      return null;
    }
    _name = await sink.finish();
    _saved = true;
    Received.history.add(_name);
    _report(done: true);
    write(const FileResult(true));
    await _close(socket, replies);
    return null;
  }

  /// The computer closes the connection after it reads the answer.
  Future<void> _close(Socket socket, StreamIterator<Message> replies) async {
    try {
      await socket.flush();
      await replies.moveNext().timeout(const Duration(seconds: 5));
    } on Exception {
      // The result is already reported.
    }
  }

  void _report({bool done = false, bool waiting = false, String? error}) =>
      _onProgress?.call(
        TransferProgress(
          name: _name,
          size: _size,
          bytes: _received,
          elapsed: _watch.elapsed,
          done: done,
          waiting: waiting,
          error: error,
        ),
      );
}
