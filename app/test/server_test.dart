import 'dart:io';

import 'package:flawless/protocol/frame_codec.dart';
import 'package:flawless/protocol/messages.dart';
import 'package:flawless/security/server_certificate.dart';
import 'package:flawless/server/desktop_server.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final certificate = ServerCertificate.generate();
  late DesktopServer server;
  late int port;

  setUp(() async {
    server = DesktopServer(
      token: 'secret',
      deviceName: 'pc',
      certificate: certificate,
    );
    port = await server.start(port: 0);
  });

  tearDown(() => server.stop());

  Future<Message> greet(String token) async {
    final socket = await SecureSocket.connect(
      '127.0.0.1',
      port,
      // The fingerprint check is covered in client_test.dart.
      onBadCertificate: (_) => true,
    );
    final decoder = FrameDecoder();
    socket.add(
      Hello(
        token: token,
        deviceName: 'phone',
        channel: ChannelKind.control,
      ).toFrame().encode(),
    );
    final reply = await socket
        .map((chunk) => decoder.add(chunk))
        .expand((frames) => frames)
        .map(Message.fromFrame)
        .first
        .timeout(const Duration(seconds: 5));
    socket.destroy();
    return reply;
  }

  test('accepts the right token', () async {
    expect(await greet('secret'), isA<Welcome>());
  });

  test('rejects a wrong token', () async {
    expect(await greet('wrong'), isA<Reject>());
  });
}
