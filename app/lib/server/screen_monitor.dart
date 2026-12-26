import 'dart:async';

import '../protocol/messages.dart';

class ScreenStats {
  const ScreenStats({
    required this.width,
    required this.height,
    required this.fps,
    required this.mbps,
  });

  final int width;
  final int height;
  final int fps;

  /// Megabits per second.
  final double mbps;
}

/// Measures the phone's video, once a second.
class ScreenMonitor {
  ScreenMonitor(this.onStats);

  final void Function(ScreenStats? stats) onStats;

  Timer? _timer;
  int _frames = 0;
  int _bytes = 0;
  int _width = 0;
  int _height = 0;
  final _clock = Stopwatch();

  /// False until the first key frame: a video can only start with one.
  bool add(VideoFrame frame) {
    if (_timer == null) {
      if (!frame.key) return false;
      _clock
        ..reset()
        ..start();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _report());
    }
    _frames++;
    _bytes += frame.data.length;
    _width = frame.width;
    _height = frame.height;
    return true;
  }

  void _report() {
    final seconds = _clock.elapsedMicroseconds / 1e6;
    if (seconds <= 0) return;
    onStats(
      ScreenStats(
        width: _width,
        height: _height,
        fps: (_frames / seconds).round(),
        mbps: _bytes * 8 / seconds / 1e6,
      ),
    );
    _frames = 0;
    _bytes = 0;
    _clock.reset();
  }

  void stop() {
    if (_timer == null) return;
    _timer?.cancel();
    _timer = null;
    _frames = 0;
    _bytes = 0;
    onStats(null);
  }
}
