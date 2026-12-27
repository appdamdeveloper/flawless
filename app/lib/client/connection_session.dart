import 'dart:async';

import 'pull_queue.dart';
import '../protocol/shared_text.dart';
import '../server/pairing.dart';
import 'mobile_client.dart';
import 'remote_control.dart';

enum LinkState { connecting, connected, reconnecting, failed }

/// Keeps one computer connected until [stop] is called.
class ConnectionSession {
  ConnectionSession(
    this.info, {
    required this.deviceName,
    this.onChanged,
    this.timeout = const Duration(seconds: 4),
    this.heartbeat = const Duration(seconds: 2),
  }) {
    text.send = (update) => _connection?.send(update);
  }

  /// Lives as long as the session, so it survives reconnecting.
  final text = SharedText();
  late final _pulls = PullQueue(this);

  /// The computer wants to send a file.
  void Function(int id)? onFile;

  /// The computer asks to see the screen.
  void Function()? onScreenRequest;

  final PairingInfo info;
  final String deviceName;
  final void Function()? onChanged;
  final Duration timeout;
  final Duration heartbeat;

  LinkState get state => _state;
  LinkState _state = LinkState.connecting;

  /// Null while not connected.
  MobileConnection? get connection => _connection;
  MobileConnection? _connection;

  String serverName = '';

  /// The address of the latest successful connection.
  String lastIp = '';

  /// Why [state] is [LinkState.failed].
  String? error;

  static const _delays = [1, 2, 4, 5];
  int _attempt = 0;
  bool _stopped = false;
  Completer<void>? _wake;

  /// The first attempt is not repeated, so that the user sees what is wrong.
  /// After one success, the session reconnects by itself.
  Future<void> start() async {
    var connectedBefore = false;
    var wrongCertificates = 0;
    while (!_stopped) {
      try {
        final connection = await MobileConnection.connect(
          info,
          deviceName: deviceName,
          timeout: timeout,
          heartbeat: heartbeat,
          onText: (update) => text.accept(update, winsTie: true),
          onFile: (id) => onFile?.call(id),
          onPull: _pulls.add,
          onInput: (input) => input.action == 'share'
              ? onScreenRequest?.call()
              : applyInput(input),
        );
        if (_stopped) return connection.close();
        _connection = connection;
        serverName = connection.serverName;
        lastIp = connection.ip;
        connectedBefore = true;
        wrongCertificates = 0;
        _attempt = 0;
        // Edits made while the link was down.
        if (text.isUsed) connection.send(text.update);
        _set(LinkState.connected);
        await connection.closed;
        _connection = null;
        if (_stopped) return;
        _set(LinkState.reconnecting);
      } on ConnectException catch (e) {
        if (_stopped) return;
        // Three in a row: the computer app was restarted (new certificate).
        wrongCertificates = e.wrongCertificate ? wrongCertificates + 1 : 0;
        if (!connectedBefore || e.fatal || wrongCertificates >= 3) {
          error = e.message;
          return _set(LinkState.failed);
        }
      }
      await _pause();
    }
  }

  /// Skips the current wait, for example when the app returns to the screen.
  void retryNow() {
    _attempt = 0;
    final wake = _wake;
    if (wake != null && !wake.isCompleted) wake.complete();
  }

  void stop() {
    _stopped = true;
    _pulls.stop();
    _connection?.close();
    retryNow();
  }

  Future<void> _pause() async {
    final wake = _wake = Completer<void>();
    final seconds = _delays[_attempt < _delays.length ? _attempt : 3];
    _attempt++;
    final timer = Timer(Duration(seconds: seconds), () {
      if (!wake.isCompleted) wake.complete();
    });
    await wake.future;
    timer.cancel();
    _wake = null;
  }

  void _set(LinkState state) {
    _state = state;
    onChanged?.call();
  }
}
