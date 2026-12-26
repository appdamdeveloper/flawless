import 'dart:async';
import 'dart:io';

import '../files/file_hash.dart';
import '../files/file_sink.dart';
import '../files/transfer_progress.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import '../server/pairing.dart';
import 'mobile_client.dart';

/// Downloads one file from the computer on its own connection.
class FileDownloader {
  FileDownloader(this.info, {required this.ip, required this.deviceName});

  static const _timeout = Duration(seconds: 30);

  final PairingInfo info;
  final String ip;
  final String deviceName;

  SecureSocket? _socket;
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _socket?.destroy();
  }

  /// Reports the result in the last [TransferProgress].
  Future<void> receive(
    int id,
    FileSink sink,
    void Function(TransferProgress progress) onProgress,
  ) async {
    final watch = Stopwatch()..start();
    var name = 'File';
    var size = 0;
    var received = 0;
    var saved = false;
    void report({bool done = false, String? error}) => onProgress(
          TransferProgress(
            name: name,
            size: size,
            bytes: received,
            elapsed: watch.elapsed,
            done: done,
            error: error,
          ),
        );

    try {
      final socket = await MobileConnection.secureSocket(ip, info);
      _socket = socket;
      if (_cancelled) return report(error: 'Cancelled.');
      socket.done.then((_) {}, onError: (Object _) {});
      final decoder = FrameDecoder();
      final replies = StreamIterator<Message>(
        socket.expand(decoder.add).map(Message.fromFrame),
      );
      Future<Message?> next() async =>
          await replies.moveNext().timeout(_timeout) ? replies.current : null;
      void write(Message message) => socket.add(message.toFrame().encode());

      write(
        Hello(
          token: info.token,
          deviceName: deviceName,
          channel: ChannelKind.files,
        ),
      );
      if (await next() is! Welcome) {
        return report(error: 'The computer refused the connection.');
      }
      write(FileRequest(id));
      final offer = await next();
      if (offer is! FileOffer) {
        return report(error: 'The file is no longer available.');
      }
      name = offer.name;
      size = offer.size;
      report();
      await sink.create(name);
      final hash = FileHash();
      while (received < size) {
        final chunk = await next();
        if (chunk is! FileChunk || received + chunk.data.length > size) {
          return report(
            error: _cancelled ? 'Cancelled.' : 'The transfer stopped.',
          );
        }
        final writing = sink.write(chunk.data);
        hash.add(chunk.data);
        await writing;
        received += chunk.data.length;
        report();
      }
      final digest = await next();
      if (digest is! FileDigest) {
        return report(
          error: _cancelled ? 'Cancelled.' : 'The transfer stopped.',
        );
      }
      if (digest.digest != hash.close()) {
        report(error: 'The file arrived damaged. Send it again.');
        write(const FileResult(false));
        await socket.flush();
        await replies.moveNext().timeout(const Duration(seconds: 5));
        return;
      }
      name = await sink.finish();
      saved = true;
      report(done: true);
      write(const FileResult(true));
      await socket.flush();
      // The computer closes the connection after it reads the answer.
      await replies.moveNext().timeout(const Duration(seconds: 5));
    } on Exception {
      if (!saved) {
        report(error: _cancelled ? 'Cancelled.' : 'Cannot receive the file.');
      }
    } finally {
      _socket?.destroy();
      if (!saved) {
        try {
          await sink.discard();
        } on Exception {
          // Nothing to do: the transfer already has its result.
        }
      }
    }
  }
}
