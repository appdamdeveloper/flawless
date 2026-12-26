import 'dart:async';

import 'package:flawless/client/connection_session.dart';
import 'package:flawless/client/mobile_client.dart';
import 'package:flawless/security/server_certificate.dart';
import 'package:flawless/server/desktop_server.dart';
import 'package:flawless/server/pairing.dart';
import 'package:flutter_test/flutter_test.dart';

const _short = Duration(milliseconds: 200);

Future<void> waitFor(bool Function() done) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > const Duration(seconds: 10)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  final certificate = ServerCertificate.generate();
  final servers = <DesktopServer>[];
  var clients = <String>[];

  Future<int> serve({
    int port = 0,
    String token = 'secret',
    Duration idle = const Duration(seconds: 2),
  }) {
    final server = DesktopServer(
      token: token,
      deviceName: 'pc',
      certificate: certificate,
      idleTimeout: idle,
      onClientsChanged: (names) => clients = names,
    );
    servers.add(server);
    return server.start(port: port);
  }

  PairingInfo info(int port) => PairingInfo(
    ips: const ['127.0.0.1'],
    port: port,
    token: 'secret',
    fingerprint: certificate.fingerprint,
  );

  tearDown(() async {
    for (final server in servers) {
      await server.stop();
    }
    servers.clear();
    clients = [];
  });

  test('pings keep the connection open', () async {
    final port = await serve(idle: const Duration(seconds: 1));
    final c = await MobileConnection.connect(
      info(port),
      deviceName: 'p',
      heartbeat: _short,
    );
    var closed = false;
    unawaited(c.closed.then((_) => closed = true));
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(closed, false);
    expect(clients, ['p']);
    c.close();
  });

  test('the computer drops a silent phone', () async {
    final port = await serve(idle: const Duration(milliseconds: 500));
    final c = await MobileConnection.connect(
      info(port),
      deviceName: 'p',
      heartbeat: const Duration(minutes: 1),
    );
    await c.closed.timeout(const Duration(seconds: 5));
    await waitFor(() => clients.isEmpty);
  });

  test('reconnects when the server returns', () async {
    final port = await serve();
    final session = ConnectionSession(
      info(port),
      deviceName: 'p',
      heartbeat: _short,
    );
    unawaited(session.start());
    await waitFor(() => session.state == LinkState.connected);

    await servers.single.stop();
    await waitFor(() => session.state == LinkState.reconnecting);

    await serve(port: port);
    session.retryNow();
    await waitFor(() => session.state == LinkState.connected);
    session.stop();
  });

  test('stops retrying when the code is refused', () async {
    final port = await serve();
    final session = ConnectionSession(info(port), deviceName: 'p');
    unawaited(session.start());
    await waitFor(() => session.state == LinkState.connected);

    await servers.single.stop();
    await serve(port: port, token: 'new');
    await waitFor(() => session.state == LinkState.failed);
    expect(session.error, contains('old'));
    session.stop();
  });
}
