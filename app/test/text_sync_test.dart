import 'dart:async';

import 'package:flawless/client/connection_session.dart';
import 'package:flawless/security/server_certificate.dart';
import 'package:flawless/server/desktop_server.dart';
import 'package:flawless/server/pairing.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> waitFor(bool Function() done) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > const Duration(seconds: 10)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  final certificate = ServerCertificate.generate();

  test('text moves both ways and survives reconnecting', () async {
    DesktopServer create() => DesktopServer(
      token: 'secret',
      deviceName: 'pc',
      certificate: certificate,
    );
    var server = create();
    final port = await server.start(port: 0);
    server.text.edit('written before the phone came');

    final session = ConnectionSession(
      PairingInfo(
        ips: const ['127.0.0.1'],
        port: port,
        token: 'secret',
        fingerprint: certificate.fingerprint,
      ),
      deviceName: 'p',
    );
    unawaited(session.start());
    await waitFor(() => session.text.text == server.text.text);

    session.text.edit('من الموبايل');
    await waitFor(() => server.text.text == 'من الموبايل');
    server.text.edit('void main() {\n}');
    await waitFor(() => session.text.text == 'void main() {\n}');

    await server.stop();
    await waitFor(() => session.state == LinkState.reconnecting);
    session.text.edit('typed offline');

    server = create();
    await server.start(port: port);
    session.retryNow();
    await waitFor(() => server.text.text == 'typed offline');

    session.stop();
    await server.stop();
  });
}
