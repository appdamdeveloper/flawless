import '../protocol/messages.dart';

/// Sends video frames one write at a time. When the network is late, old
/// frames are thrown away, and sending continues from a new key frame.
class VideoQueue {
  VideoQueue({
    required this.write,
    required this.requestKeyFrame,
    this.maxWaiting = 3,
  });

  /// Completes when the network took the frame.
  final Future<void> Function(VideoFrame frame) write;
  final void Function() requestKeyFrame;
  final int maxWaiting;

  final _waiting = <VideoFrame>[];
  bool _writing = false;
  bool _needKey = true;
  bool _closed = false;

  void add(VideoFrame frame) {
    if (_closed) return;
    if (_needKey && !frame.key) return;
    _needKey = false;
    if (_waiting.length >= maxWaiting) {
      _waiting.clear();
      if (!frame.key) {
        _needKey = true;
        requestKeyFrame();
        return;
      }
    }
    _waiting.add(frame);
    if (!_writing) _drain();
  }

  Future<void> _drain() async {
    _writing = true;
    try {
      while (_waiting.isNotEmpty && !_closed) {
        await write(_waiting.removeAt(0));
      }
    } on Exception {
      // The owner of the socket sees that it closed.
      close();
    }
    _writing = false;
  }

  void close() {
    _closed = true;
    _waiting.clear();
  }
}
