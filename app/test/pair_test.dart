import 'package:flawless/security/server_certificate.dart';
import 'package:flawless/server/pair_exchange.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('gives the token only for the right number', () async {
    final certificate = ServerCertificate.generate();
    var shown = '';
    final host = PairHost(
      certificate: certificate,
      token: 'secret',
      serverPort: 45454,
      ask: (name, number, typed) async {
        shown = number;
        return typed;
      },
    );
    final port = await host.start();
    addTearDown(host.stop);

    Future<PairRequest> ask() =>
        PairRequest.start('127.0.0.1', port, name: 'test');
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 300));

    final wrong = await ask();
    await settle();
    expect(await wrong.confirm(shown == '000000' ? '1' : '000000'), isNull);
    await settle();

    final right = await ask();
    await settle();
    final info = await right.confirm(shown);
    expect(info?.token, 'secret');
    expect(info?.fingerprint, certificate.fingerprint);
  });
}
