import 'package:flutter/services.dart';

import '../protocol/messages.dart';

const _channel = MethodChannel('flawless/control');

/// On the phone: does what the computer's mouse asked.
Future<void> applyInput(RemoteInput input) async {
  try {
    await _channel.invokeMethod<void>('input', {
      'action': input.action,
      'points': input.points,
      'ms': input.ms,
    });
  } on MissingPluginException {
    // Not on Android.
  } on PlatformException {
    // A lost touch is not worth a message.
  }
}

Future<bool> controlEnabled() async =>
    await _channel.invokeMethod<bool>('enabled') ?? false;

Future<void> askControl() => _channel.invokeMethod<void>('ask');
