import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../files/received.dart';
import '../server/pairing.dart';
import 'connection_session.dart';
import 'keep_alive.dart';
import 'send_queue.dart';

/// The phone's connection. It belongs to the app, not to a page.
class AppLink extends ChangeNotifier {
  AppLink._() {
    // The button in the notification.
    KeepAlive.onDisconnect(disconnect);
    const files = MethodChannel('flawless/files');
    Received.history.open(
      read: () => files.invokeMethod<String>('loadHistory'),
      write: (data) => files.invokeMethod<void>('saveHistory', data),
    );
  }

  static final instance = AppLink._();

  /// Grows each time the computer asks to see the screen.
  final screenRequests = ValueNotifier(0);

  late final queue = SendQueue(() => _session);

  ConnectionSession? get session => _session;
  ConnectionSession? _session;

  /// Why the last code could not be used.
  String? get message => _message;
  String? _message;

  /// Handles a scanned code.
  void connect(String raw) {
    if (_message != null || _session != null) return;
    final info = PairingInfo.decode(raw);
    if (info == null) {
      _message = 'This is not a Flawless code.';
      return notifyListeners();
    }
    late final ConnectionSession session;
    session = ConnectionSession(
      info,
      deviceName: 'Android phone',
      onChanged: () {
        if (_session != session) return;
        KeepAlive.set(
          session.state == LinkState.connected ||
              session.state == LinkState.reconnecting,
        );
        KeepAlive.online(session.state == LinkState.connected);
        notifyListeners();
        queue.pump();
      },
    );
    session.onScreenRequest = () => screenRequests.value++;
    _session = session;
    notifyListeners();
    session.start();
  }

  /// Ends the session, so that a new code can be scanned.
  void disconnect() {
    // Shared files still wait if no computer was connected.
    final state = _session?.state;
    if (state == LinkState.connected || state == LinkState.reconnecting) {
      queue.cancel();
    }
    _session?.stop();
    _session = null;
    _message = null;
    KeepAlive.set(false);
    notifyListeners();
  }
}
