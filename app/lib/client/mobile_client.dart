import 'dart:async';
import 'dart:io';

import 'folder_list.dart';
import 'thumbnails.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import '../security/fingerprint.dart';
import '../server/pairing.dart';

class ConnectException implements Exception {
  const ConnectException(
    this.message, {
    this.fatal = false,
    this.wrongCertificate = false,
  });

  final String message;

  /// The computer refused us: trying again cannot help.
  final bool fatal;

  /// Some computer answered, but not the one in the QR code.
  final bool wrongCertificate;

  @override
  String toString() => message;
}

/// An accepted control connection to the desktop.
class MobileConnection {
  MobileConnection._(this._socket, this._onText, this._onFile);

  final Socket _socket;
  final void Function(TextUpdate update)? _onText;
  final void Function(int id)? _onFile;
  void Function(String path, int id)? _onPull;
  void Function(RemoteInput input)? _onInput;
  void Function(ListResult result)? _onList;
  void Function(ThumbResult result)? _onShot;
  final _closed = Completer<void>();
  String serverName = '';
  Timer? _heartbeat;

  /// Pings sent since the computer was last heard from.
  int _unanswered = 0;

  /// Completes when the connection ends for any reason.
  Future<void> get closed => _closed.future;

  /// The computer's address that answered.
  String get ip => _ip;
  String _ip = '';

  /// A second connection to the same computer, with the same certificate check.
  static Future<SecureSocket> secureSocket(
    String ip,
    PairingInfo info, {
    Duration timeout = const Duration(seconds: 4),
  }) => _secureConnect(ip, info, timeout, () {});

  /// Does nothing after the connection has ended.
  void send(Message message) {
    if (!_closed.isCompleted) _socket.add(message.toFrame().encode());
  }

  void close() {
    _heartbeat?.cancel();
    _socket.destroy();
    if (!_closed.isCompleted) _closed.complete();
  }

  /// Tries every address in the QR code until one of them answers.
  static Future<MobileConnection> connect(
    PairingInfo info, {
    required String deviceName,
    Duration timeout = const Duration(seconds: 4),
    Duration heartbeat = const Duration(seconds: 2),
    void Function(TextUpdate update)? onText,
    void Function(int id)? onFile,
    void Function(String path, int id)? onPull,
    void Function(RemoteInput input)? onInput,
    void Function(ListResult result)? onList,
    void Function(ThumbResult result)? onShot,
  }) async {
    var insecure = false;
    for (final ip in info.ips) {
      final Socket socket;
      try {
        // Another machine, or an old code: its certificate does not match.
        socket = await _secureConnect(
          ip,
          info,
          timeout,
          () => insecure = true,
        );
      } on TlsException {
        continue;
      } on SocketException {
        continue;
      } on TimeoutException {
        continue;
      }
      final connection = MobileConnection._(socket, onText, onFile)
        .._ip = ip
        .._onPull = onPull
        .._onInput = onInput
        .._onList = onList
        .._onShot = onShot;
      try {
        await connection._greet(info.token, deviceName).timeout(timeout);
        connection._startHeartbeat(heartbeat);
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
        'Secure connection failed. Use the code that is on the screen now, '
        'and make sure both apps are up to date.',
        wrongCertificate: true,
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
    void Function() onWrongCertificate,
  ) async {
    bool matches(X509Certificate certificate) {
      final same = info.trusts(certificateFingerprint(certificate.der));
      if (!same) onWrongCertificate();
      return same;
    }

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
    socket.setOption(SocketOption.tcpNoDelay, true);
    return socket;
  }

  /// A lost hotspot does not close the socket, so silence is the only sign.
  /// Counting pings (not time) is safe when Android pauses the app.
  void _startHeartbeat(Duration interval) {
    if (_closed.isCompleted) return;
    var id = 0;
    _heartbeat = Timer.periodic(interval, (_) {
      if (_unanswered >= 3) return close();
      _unanswered++;
      _socket.add(Ping(id++).toFrame().encode());
    });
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
        _unanswered = 0;
        try {
          for (final frame in decoder.add(chunk)) {
            final message = Message.fromFrame(frame);
            if (welcome.isCompleted) {
              if (message is TextUpdate) _onText?.call(message);
              if (message is FileReady) _onFile?.call(message.id);
              if (message is RemoteInput) _onInput?.call(message);
              if (message is ListResult) _onList?.call(message);
              if (message is ThumbResult) _onShot?.call(message);
              if (message is PullRequest) {
                _onPull?.call(message.path, message.id);
              }
              if (message is ThumbRequest) {
                phoneThumb(message).then((result) {
                  if (!_closed.isCompleted) send(result);
                });
              }
              if (message is ListRequest) {
                // Only a phone has storage to browse.
                final listing = Platform.isWindows
                    ? Future.value(
                        ListResult(
                          message.id,
                          const [],
                          'Browsing works with phones only.',
                        ),
                      )
                    : listPhoneFolder(message);
                listing.then((result) {
                  if (!_closed.isCompleted) send(result);
                });
              }
              continue;
            }
            if (message is Welcome) {
              serverName = message.deviceName;
              welcome.complete();
            } else if (message is Reject) {
              welcome.completeError(
                ConnectException(
                  message.reason == 'token'
                      ? 'Wrong or old code. Use the code on the screen now.'
                      : 'Update both apps to the same version.',
                  fatal: true,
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
