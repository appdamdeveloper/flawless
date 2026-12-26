import 'dart:async';
import 'dart:io';

import '../files/file_hash.dart';
import '../files/file_source.dart';
import '../files/transfer_progress.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import '../server/pairing.dart';
import 'mobile_client.dart';

/// Sends one file on its own connection.
class FileSender {
  FileSender(this.info, {required this.ip, required this.deviceName});

  static const int chunkSize = 1024 * 1024;
  static const _timeout = Duration(seconds: 30);

  final PairingInfo info;

  /// The address that the control connection uses.
  final String ip;
  final String deviceName;

  SecureSocket? _socket;
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _socket?.destroy();
  }

  /// Reports the result in the last [TransferProgress] and closes [source].
  Future<void> send(
    FileSource source,
    void Function(TransferProgress progress) onProgress,
  ) async {
    final watch = Stopwatch()..start();
    var sent = 0;
    void report({bool done = false, String? error}) => onProgress(
          TransferProgress(
            name: source.name,
            size: source.size,
            bytes: sent,
            elapsed: watch.elapsed,
            done: done,
            error: error,
          ),
        );

    try {
      report();
      final socket = await MobileConnection.secureSocket(ip, info);
      _socket = socket;
      if (_cancelled) return report(error: 'Cancelled.');
      socket.done.then((_) {}, onError: (Object _) {});
      final decoder = FrameDecoder();
      final replies = StreamIterator<Message>(
        socket.expand(decoder.add).map(Message.fromFrame),
      );

      void write(Message message) => socket.add(message.toFrame().encode());

      write(
        Hello(
          token: info.token,
          deviceName: deviceName,
          channel: ChannelKind.files,
        ),
      );
      if (!await replies.moveNext().timeout(_timeout) ||
          replies.current is! Welcome) {
        return report(error: 'The computer refused the file.');
      }

      write(FileOffer(name: source.name, size: source.size));
      // The computer can answer early, for example when its disk is full.
      var answered = false;
      final answer = replies.moveNext().then((has) {
        answered = true;
        return has ? replies.current : null;
      });
      answer.then((_) {}, onError: (Object _) {});

      final hash = FileHash();
      while (sent < source.size && !answered && !_cancelled) {
        final chunk = await source.read(chunkSize);
        if (chunk.isEmpty) return report(error: 'Cannot read the whole file.');
        write(FileChunk(chunk));
        // Hashed while the chunk is on its way.
        hash.add(chunk);
        // Waiting here keeps only one chunk in memory.
        await socket.flush().timeout(_timeout);
        sent += chunk.length;
        report();
      }
      if (_cancelled) return report(error: 'Cancelled.');
      if (!answered) write(FileDigest(hash.close()));

      final reply = await answer.timeout(_timeout);
      if (reply is FileResult && reply.ok) return report(done: true);
      report(error: 'The computer could not save the file.');
    } on Exception {
      report(error: _cancelled ? 'Cancelled.' : 'The connection was lost.');
    } finally {
      _socket?.destroy();
      try {
        await source.close();
      } on Exception {
        // Nothing to do: the transfer already has its result.
      }
    }
  }
}
