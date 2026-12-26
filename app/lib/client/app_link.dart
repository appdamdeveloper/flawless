import 'package:flutter/foundation.dart';

import '../server/pairing.dart';
import 'connection_session.dart';
import 'keep_alive.dart';

/// The phone's connection. It belongs to the app, not to a page.
class AppLink extends ChangeNotifier {
  AppLink._() {
    // The button in the notification.
    KeepAlive.onDisconnect(disconnect);
  }

  static final instance = AppLink._();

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
        notifyListeners();
      },
    );
    _session = session;
    notifyListeners();
    session.start();
  }

  /// Ends the session, so that a new code can be scanned.
  void disconnect() {
    _session?.stop();
    _session = null;
    _message = null;
    KeepAlive.set(false);
    notifyListeners();
  }
}
