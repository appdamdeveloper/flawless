import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flawless/client/video_queue.dart';
import 'package:flawless/protocol/frame_codec.dart';
import 'package:flawless/protocol/messages.dart';
import 'package:flawless/security/server_certificate.dart';
import 'package:flawless/server/desktop_server.dart';
import 'package:flawless/server/screen_monitor.dart';
import 'package:flutter_test/flutter_test.dart';

VideoFrame frame(int value, {bool key = false}) => VideoFrame(
      Uint8List.fromList([value]),
      key: key,
      width: 720,
      height: 1600,
    );

void main() {
  test('a late network drops frames until a new key frame', () async {
    final sent = <int>[];
    final gate = Completer<void>();
    var asked = 0;
    final queue = VideoQueue(
      write: (f) {
        sent.add(f.data.first);
        return gate.future;
      },
      requestKeyFrame: () => asked++,
      maxWaiting: 2,
    );
    queue.add(frame(0)); // Not a key frame: ignored.
    queue.add(frame(1, key: true)); // Being written.
    queue.add(frame(2));
    queue.add(frame(3));
    queue.add(frame(4)); // Too late: 2, 3 and 4 are dropped.
    queue.add(frame(5));
    queue.add(frame(6, key: true));
    gate.complete();
    await Future<void>.delayed(Duration.zero);
    expect(sent, [1, 6]);
    expect(asked, 1);
  });

  test('a gesture survives the trip', () {
    const sent = RemoteInput('gesture', points: [0, 0.5, 1, 1], ms: 120);
    final got = Message.fromFrame(
      FrameDecoder().add(sent.toFrame().encode()).single,
    ) as RemoteInput;
    expect(got.action, 'gesture');
    expect(got.points, [0, 0.5, 1, 1]);
    expect(got.ms, 120);
  });

  test('the computer receives the video channel', () async {
    final folder = await Directory.systemTemp.createTemp('screen');
    final got = <int>[];
    final shown = Completer<ScreenStats>();
    final ended = Completer<void>();
    final server = DesktopServer(
      token: 't',
      deviceName: 'pc',
      certificate: ServerCertificate.generate(),
      receiveFolder: folder,
      onFrame: (f) => got.addAll(f.data),
      onScreen: (stats) {
        if (stats == null) {
          ended.complete();
        } else if (!shown.isCompleted) {
          shown.complete(stats);
        }
      },
    );
    final port = await server.start(port: 0);
    final socket = await SecureSocket.connect(
      '127.0.0.1',
      port,
      onBadCertificate: (_) => true,
    );
    socket.listen((_) {}, onError: (Object _) {});
    socket.add(
      const Hello(token: 't', deviceName: 'phone', channel: ChannelKind.video)
          .toFrame()
          .encode(),
    );
    socket.add(frame(7, key: true).toFrame().encode());
    socket.add(frame(8).toFrame().encode());

    final stats = await shown.future.timeout(const Duration(seconds: 10));
    expect(stats.width, 720);
    server.stopScreen();
    await ended.future;
    await server.stop();
    socket.destroy();
    expect(got, [7, 8]);
    await folder.delete(recursive: true);
  });
}
