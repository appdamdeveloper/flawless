import 'dart:async';
import 'dart:io';

import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import '../security/fingerprint.dart';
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
    var insecure = false;
    for (final ip in info.ips) {
      final Socket socket;
      try {
        socket = await _secureConnect(ip, info, timeout);
      } on TlsException {
        // Another machine, or an old code: its certificate does not match.
        insecure = true;
        continue;
      } on SocketException {
        continue;
      } on TimeoutException {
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
    if (insecure) {
      throw const ConnectException(
        'Secure connection failed. Scan the code on the screen again, and '
        'make sure both apps are up to date.',
      );
    }
    throw const ConnectException(
      'Cannot reach the computer. Check that both devices are on the same '
      'hotspot and that Windows Firewall allows Flawless.',
    );
  }

  /// Connects with TLS and accepts only the certificate named in the QR code.
  static Future<SecureSocket> _secureConnect(
    String ip,
    PairingInfo info,
    Duration timeout,
  ) async {
    bool matches(X509Certificate certificate) =>
        certificateFingerprint(certificate.der) == info.fingerprint;

    final attempt = SecureSocket.connect(
      ip,
      info.port,
      // No trusted roots: every certificate goes through [matches].
      context: SecurityContext(withTrustedRoots: false),
      onBadCertificate: matches,
      timeout: timeout,
    );
    final SecureSocket socket;
    try {
      socket = await attempt.timeout(timeout);
    } on TimeoutException {
      attempt.then((late) => late.destroy(), onError: (Object _) {});
      rethrow;
    }
    final certificate = socket.peerCertificate;
    if (certificate == null || !matches(certificate)) {
      socket.destroy();
      throw const HandshakeException('wrong certificate');
    }
    return socket;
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
              welcome.completeError(
                ConnectException(
                  message.reason == 'token'
                      ? 'This code is old. Scan the code on the screen again.'
                      : 'Update both apps to the same version.',
                ),
              );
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
