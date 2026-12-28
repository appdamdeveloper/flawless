import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../files/transfers.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import 'connection_session.dart';
import 'mobile_client.dart';
import 'video_queue.dart';

/// Sends this phone's screen on its own video connection.
class ScreenShare {
  ScreenShare(this.session, {required this.onEnded});

  static const _channel = MethodChannel('flawless/screen');
  static const _frames = EventChannel('flawless/screen_frames');

  final ConnectionSession session;

  /// [error] is empty after a normal end.
  final void Function(String error) onEnded;

  /// True while this phone shows its screen.
  static bool sharing = false;

  SecureSocket? _socket;
  VideoQueue? _queue;
  StreamSubscription<Object?>? _events;
  bool _stopped = false;

  Future<void> start() async {
    sharing = true;
    try {
      final socket = await MobileConnection.secureSocket(
        session.lastIp,
        session.info,
      );
      if (_stopped) return socket.destroy();
      _socket = socket;
      await _greet(socket).timeout(const Duration(seconds: 5));
      if (_stopped) return;
      _queue = VideoQueue(
        write: (frame) {
          socket.add(frame.toFrame().encode());
          return socket.flush();
        },
        requestKeyFrame: () => _channel.invokeMethod<void>('keyFrame'),
      );
      _events = _frames.receiveBroadcastStream().listen(_onEvent);
      Transfers.onChanged = _makeRoom;
      _makeRoom(Transfers.busy);
      await _channel.invokeMethod<void>('start');
    } on Exception {
      stop('Could not start screen sharing.');
    }
  }

  /// Files go first: the video uses less of the network while they move.
  void _makeRoom(bool busy) => _channel.invokeMethod<void>('lowRate', busy);

  Future<void> _greet(SecureSocket socket) {
    final welcome = Completer<void>();
    final decoder = FrameDecoder();

    // The computer closes this connection to stop the sharing.
    void end([Object? _]) {
      if (!welcome.isCompleted) {
        welcome.completeError(const SocketException('closed'));
      }
      stop();
    }

    socket.done.then((_) {}, onError: end);
    socket.listen(
      (chunk) {
        try {
          for (final frame in decoder.add(chunk)) {
            if (Message.fromFrame(frame) is Welcome && !welcome.isCompleted) {
              welcome.complete();
            }
          }
        } on ProtocolException {
          end();
        }
      },
      onError: end,
      onDone: end,
    );
    socket.add(
      Hello(
        token: session.info.token,
        deviceName: session.deviceName,
        channel: ChannelKind.video,
      ).toFrame().encode(),
    );
    return welcome.future;
  }

  void _onEvent(Object? event) {
    if (event case {'stopped': String error}) return stop(error);
    if (event case {
      'data': Uint8List data,
      'key': bool key,
      'w': int width,
      'h': int height,
    }) {
      // Larger than a protocol frame allows.
      if (data.length > maxBodyBytes - 1024) return;
      _queue?.add(VideoFrame(data, key: key, width: width, height: height));
    }
  }

  void stop([String error = '']) {
    if (_stopped) return;
    _stopped = true;
    sharing = false;
    if (Transfers.onChanged == _makeRoom) Transfers.onChanged = null;
    _queue?.close();
    _events?.cancel();
    _socket?.destroy();
    _channel.invokeMethod<void>('stop');
    onEnded(error);
  }
}
