import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../protocol/messages.dart';

/// The Windows H.264 decoder behind a Flutter texture.
class ScreenPlayer {
  static const _channel = MethodChannel('flawless/video');

  /// Null until the decoder is ready.
  final textureId = ValueNotifier<int?>(null);
  bool _open = false;
  int _generation = 0;

  void add(VideoFrame frame) {
    if (!_open) _start();
    // Calls arrive in order, so there is no need to wait for "open".
    _channel.invokeMethod<void>(frame.key ? 'keyFrame' : 'frame', frame.data);
  }

  Future<void> _start() async {
    _open = true;
    final generation = ++_generation;
    final id = await _channel.invokeMethod<int>('open');
    if (_open && generation == _generation) textureId.value = id;
  }

  /// The time from arrival to picture, and what is wrong (or empty).
  Future<(double, String)> status() async {
    final map = await _channel.invokeMapMethod<String, Object?>('status');
    return (
      map?['ms'] as double? ?? 0,
      map?['error'] as String? ?? '',
    );
  }

  void close() {
    if (!_open) return;
    _open = false;
    textureId.value = null;
    _channel.invokeMethod<void>('close');
  }
}
