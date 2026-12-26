import 'package:flutter/services.dart';

/// Turns the Android foreground service on and off.
class KeepAlive {
  static const _channel = MethodChannel('flawless/service');
  static bool _on = false;

  static void onDisconnect(void Function() disconnect) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'disconnect') disconnect();
    });
  }

  static Future<void> set(bool on) async {
    if (on == _on) return;
    _on = on;
    try {
      await _channel.invokeMethod<void>(on ? 'start' : 'stop');
    } on PlatformException {
      _on = !on;
    } on MissingPluginException {
      _on = !on;
    }
  }
}
