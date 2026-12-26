import 'dart:io';

import 'package:flawless/client/mobile_client.dart';
import 'package:flawless/security/server_certificate.dart';
import 'package:flawless/server/desktop_server.dart';
import 'package:flawless/server/pairing.dart';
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

  PairingInfo info(String token, {String? fingerprint}) => PairingInfo(
    ips: const ['127.0.0.1'],
    port: port,
    token: token,
    fingerprint: fingerprint ?? certificate.fingerprint,
  );

  test('decodes its own QR content', () {
    final decoded = PairingInfo.decode(info('secret').encode())!;
    expect(decoded.ips, ['127.0.0.1']);
    expect(decoded.port, port);
    expect(decoded.token, 'secret');
    expect(decoded.fingerprint, certificate.fingerprint);
  });

  test('ignores other QR codes', () {
    expect(PairingInfo.decode('https://example.com'), isNull);
    expect(PairingInfo.decode('{"v":1}'), isNull);
  });

  test('connects with the right token', () async {
    final c = await MobileConnection.connect(info('secret'), deviceName: 'p');
    expect(c.serverName, 'pc');
    c.close();
  });

  test('fails with a wrong token', () {
    expect(
      MobileConnection.connect(info('wrong'), deviceName: 'p'),
      throwsA(isA<ConnectException>()),
    );
  });

  test('refuses a certificate with another fingerprint', () async {
    final other = ServerCertificate.generate().fingerprint;
    await expectLater(
      MobileConnection.connect(
        info('secret', fingerprint: other),
        deviceName: 'p',
      ),
      throwsA(isA<ConnectException>()),
    );
    // The server is still listening after the failed handshake.
    final c = await MobileConnection.connect(info('secret'), deviceName: 'p');
    c.close();
  });

  test('gives no answer without TLS', () async {
    final socket = await Socket.connect('127.0.0.1', port);
    socket.add(List<int>.filled(64, 0));
    final reply = await socket
        .fold<int>(0, (total, chunk) => total + chunk.length)
        .timeout(const Duration(seconds: 5))
        .catchError((Object _) => 0, test: (e) => e is SocketException);
    expect(reply, lessThan(16));
    socket.destroy();
  });
}
