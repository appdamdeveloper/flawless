import 'dart:async';
import 'dart:io';

import '../files/lanes.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import '../server/pairing.dart';
import 'mobile_client.dart';

/// Opens the extra connections of one transfer and adds them to [into].
Future<void> openLanes(
  String ip,
  PairingInfo info,
  String deviceName,
  String key,
  List<SecureSocket> into,
) async {
  for (var i = 1; i < laneCount; i++) {
    final socket = await MobileConnection.secureSocket(ip, info);
    into.add(socket);
    socket.done.then((_) {}, onError: (Object _) {});
    final hello = Hello(
      token: info.token,
      deviceName: deviceName,
      channel: ChannelKind.files,
    );
    socket.add(hello.toFrame().encode());
    socket.add(FileJoin(key).toFrame().encode());
  }
}

/// Messages from several connections as one stream. Pausing the stream pauses
/// the connections, so a slow disk does not fill the memory.
class Inbox {
  Inbox() {
    _out = StreamController<Message>(
      onPause: () {
        _paused = true;
        for (final s in _subscriptions) {
          s.pause();
        }
      },
      onResume: () {
        _paused = false;
        for (final s in _subscriptions) {
          s.resume();
        }
      },
    );
  }

  late final StreamController<Message> _out;
  final _subscriptions = <StreamSubscription<List<int>>>[];
  bool _paused = false;

  Stream<Message> get stream => _out.stream;

  /// The Welcome of an extra connection is not passed on.
  void add(Socket socket, {bool extra = false}) {
    final decoder = FrameDecoder();
    final subscription = socket.listen(
      (bytes) {
        try {
          for (final frame in decoder.add(bytes)) {
            final message = Message.fromFrame(frame);
            if (!extra || message is! Welcome) _out.add(message);
          }
        } on ProtocolException catch (e) {
          _out.addError(e);
        }
      },
      onError: (Object e) => _out.addError(e),
      onDone: () => _out.addError(const SocketException('closed')),
    );
    if (_paused) subscription.pause();
    _subscriptions.add(subscription);
  }
}
