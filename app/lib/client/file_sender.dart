import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../files/file_hash.dart';
import '../files/file_source.dart';
import '../files/lanes.dart';
import '../files/resume.dart';
import '../files/transfer_progress.dart';
import '../files/transfers.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import '../server/pairing.dart';
import 'lanes_client.dart';
import 'mobile_client.dart';

/// Sends one file. If the link drops, it connects again and continues.
class FileSender {
  FileSender(
    this.info, {
    required this.ip,
    required this.deviceName,
    this.currentIp,
    this.retryDelay = const Duration(seconds: 2),
    this.giveUpAfter = defaultResumeWindow,
    this.pull = 0,
  });

  /// Set when the computer asked for this file.
  final int pull;

  final PairingInfo info;

  /// The address that the control connection uses.
  final String ip;

  /// The address can change after a reconnect.
  final String Function()? currentIp;
  final String deviceName;
  final Duration retryDelay;
  final Duration giveUpAfter;

  /// The computer knows from it that a retry is the same upload.
  final _id = newToken();
  final _stop = Completer<void>();
  SecureSocket? _socket;
  final _lanes = <SecureSocket>[];
  Timer? _kill;

  FileSource? _source;
  void Function(TransferProgress progress)? _onProgress;
  final _watch = Stopwatch();

  /// Time since the last progress.
  final _stalled = Stopwatch();
  int _sent = 0;
  bool _used = false;

  bool get _cancelled => _stop.isCompleted;

  void cancel() {
    if (_cancelled) return;
    _stop.complete();
    // Time to tell the computer to delete the partial file.
    _kill = Timer(const Duration(seconds: 3), _disconnect);
  }

  /// Reports the result in the last [TransferProgress] and closes [source].
  Future<void> send(
    FileSource source,
    void Function(TransferProgress progress) onProgress,
  ) async {
    _source = source;
    _onProgress = onProgress;
    _watch.start();
    _stalled.start();
    Transfers.begin();
    try {
      _report();
      while (!_cancelled) {
        try {
          final error = await _attempt(source);
          return _report(done: error == null, error: error);
        } on PlatformException {
          return _report(error: 'Cannot read the whole file.');
        } on FileSystemException {
          return _report(error: 'Cannot read the whole file.');
        } on Exception {
          _disconnect();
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
      _kill?.cancel();
      _disconnect();
      try {
        await source.close();
      } on Exception {
        // Nothing to do: the transfer already has its result.
      }
    }
  }

  void _disconnect() {
    _socket?.destroy();
    for (final lane in _lanes) {
      lane.destroy();
    }
    _lanes.clear();
  }

  /// One attempt. Returns null when the file is saved, else why not.
  /// Throws when the link fails.
  Future<String?> _attempt(FileSource source) async {
    final address = currentIp?.call() ?? ip;
    final socket = await MobileConnection.secureSocket(address, info);
    _socket = socket;
    if (_cancelled) return 'Cancelled.';
    socket.done.then((_) {}, onError: (Object _) {});
    final decoder = FrameDecoder();
    final replies = StreamIterator<Message>(
      socket.expand(decoder.add).map(Message.fromFrame),
    );
    Future<Message> next() async {
      if (await replies.moveNext()) return replies.current;
      throw const SocketException('closed');
    }

    Future<void> write(Message message) async {
      socket.add(message.toFrame().encode());
      await socket.flush().timeout(stallTimeout);
    }

    await write(
      Hello(
        token: info.token,
        deviceName: deviceName,
        channel: ChannelKind.files,
      ),
    );
    if (await next().timeout(stallTimeout) is! Welcome) {
      return 'The computer refused the file.';
    }

    await write(
      FileOffer(name: source.name, size: source.size, id: _id, pull: pull),
    );
    final first = await next().timeout(stallTimeout);
    if (first is FileResult) {
      // Saved just before the link dropped.
      if (first.ok) _sent = source.size;
      return first.ok ? null : 'The computer could not save the file.';
    }
    if (first is! FileResume || first.offset > source.size) {
      throw const ProtocolException('unexpected reply');
    }
    // The computer can answer early, for example when its disk is full.
    var answered = false;
    final answer = next().whenComplete(() => answered = true);
    answer.then((_) {}, onError: (Object _) {});

    if (_used) await source.rewind();
    _used = true;
    _sent = first.offset;
    final hash = FileHash();
    final complete = await skipSent(
      source,
      first.offset,
      hash,
      () => write(FileChunk(Uint8List(0))),
    );
    if (!complete) return 'Cannot read the whole file.';
    _report();
    if (worthLanes(source.size - first.offset)) {
      await openLanes(address, info, deviceName, _id, _lanes);
      for (final lane in _lanes) {
        // Nothing to read there except the Welcome.
        lane.listen((_) {}, onError: (Object _) {});
      }
    }
    final writer = LaneWriter([socket, ..._lanes]);
    var position = first.offset;
    while (position < source.size && !answered && !_cancelled) {
      final chunk = await source.read(laneChunkSize);
      if (chunk.isEmpty) return 'Cannot read the whole file.';
      final length = chunk.length;
      await writer.send(FileChunk(chunk, position), () {
        _sent += length;
        _stalled.reset();
        _report();
      });
      // Hashed while the chunk is on its way.
      hash.add(chunk);
      position += length;
    }
    if (!answered) await writer.drain();
    if (_cancelled) {
      await write(const FileResult(false));
      return 'Cancelled.';
    }
    if (!answered) await write(FileDigest(hash.close()));

    final reply = await answer.timeout(const Duration(seconds: 30));
    if (reply is FileResult && reply.ok) return null;
    return 'The computer could not save the file.';
  }

  void _report({bool done = false, bool waiting = false, String? error}) =>
      _onProgress?.call(
        TransferProgress(
          name: _source!.name,
          size: _source!.size,
          bytes: _sent,
          elapsed: _watch.elapsed,
          done: done,
          waiting: waiting,
          error: error,
        ),
      );
}
