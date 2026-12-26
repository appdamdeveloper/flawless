import 'dart:async';
import 'dart:io';

import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import '../server/pairing.dart';

class ConnectException implements Exception {
  const ConnectException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// An accepted control connection to the desktop.
class MobileConnection {
  MobileConnection._(this._socket);

  final Socket _socket;
  final _closed = Completer<void>();
  String serverName = '';

  /// Completes when the connection ends for any reason.
  Future<void> get closed => _closed.future;

  void close() {
    _socket.destroy();
    if (!_closed.isCompleted) _closed.complete();
  }

  /// Tries every address in the QR code until one of them answers.
  static Future<MobileConnection> connect(
    PairingInfo info, {
    required String deviceName,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    for (final ip in info.ips) {
      final Socket socket;
      try {
        socket = await Socket.connect(ip, info.port, timeout: timeout);
      } on SocketException {
        continue;
      }
      final connection = MobileConnection._(socket);
      try {
        await connection._greet(info.token, deviceName).timeout(timeout);
        return connection;
      } on ConnectException {
        connection.close();
        rethrow;
      } on Exception {
        connection.close();
      }
    }
    throw const ConnectException(
      'Cannot reach the computer. Check that both devices are on the same '
      'hotspot and that Windows Firewall allows Flawless.',
    );
  }

  Future<void> _greet(String token, String deviceName) {
    final welcome = Completer<void>();
    final decoder = FrameDecoder();

    void end([Object? _]) {
      if (!welcome.isCompleted) {
        welcome.completeError(const SocketException('closed'));
      }
      close();
    }

    _socket.done.then((_) {}, onError: end);
    _socket.listen(
      (chunk) {
        try {
          for (final frame in decoder.add(chunk)) {
            final message = Message.fromFrame(frame);
            if (welcome.isCompleted) continue;
            if (message is Welcome) {
              serverName = message.deviceName;
              welcome.complete();
            } else if (message is Reject) {
              welcome.completeError(ConnectException(
                message.reason == 'token'
                    ? 'This code is old. Scan the code on the screen again.'
                    : 'Update both apps to the same version.',
              ));
            }
          }
        } on ProtocolException {
          end();
        }
      },
      onError: end,
      onDone: end,
    );
    _socket.add(
      Hello(
        token: token,
        deviceName: deviceName,
        channel: ChannelKind.control,
      ).toFrame().encode(),
    );
    return welcome.future;
  }
}
