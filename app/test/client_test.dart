import 'package:flawless/client/mobile_client.dart';
import 'package:flawless/server/desktop_server.dart';
import 'package:flawless/server/pairing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DesktopServer server;
  late int port;

  setUp(() async {
    server = DesktopServer(token: 'secret', deviceName: 'pc');
    port = await server.start(port: 0);
  });

  tearDown(() => server.stop());

  PairingInfo info(String token) =>
      PairingInfo(ips: const ['127.0.0.1'], port: port, token: token);

  test('decodes its own QR content', () {
    final decoded = PairingInfo.decode(info('secret').encode())!;
    expect(decoded.ips, ['127.0.0.1']);
    expect(decoded.port, port);
    expect(decoded.token, 'secret');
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
}
