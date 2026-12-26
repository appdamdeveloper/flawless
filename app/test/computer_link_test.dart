import 'dart:async';
import 'dart:io';

import 'package:flawless/client/computer_link.dart';
import 'package:flawless/client/connection_session.dart';
import 'package:flawless/files/disk_file.dart';
import 'package:flawless/security/server_certificate.dart';
import 'package:flawless/server/computer_code.dart';
import 'package:flawless/server/desktop_server.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final certificate = ServerCertificate.generate();

  test('reads a typed address and code', () {
    final token = newServerToken();
    final code = computerCode(token, certificate.fingerprint);
    final info = computerPairing(' 192.168.137.1 ', code.toLowerCase())!;
    expect(info.port, DesktopServer.defaultPort);
    expect(info.token, token);
    expect(info.trusts(certificate.fingerprint), isTrue);
    expect(info.trusts(ServerCertificate.generate().fingerprint), isFalse);
    expect(computerPairing('10.0.0.2:5000', code)!.port, 5000);
    expect(computerPairing('hello', code), isNull);
    expect(computerPairing('10.0.0.2:0', code), isNull);
    expect(computerPairing('10.0.0.2', 'ABC'), isNull);
  });

  test('moves files between two computers', () async {
    final root = await Directory.systemTemp.createTemp('flawless');
    final there = await Directory('${root.path}/there').create();
    final here = await Directory('${root.path}/here').create();
    final s = Platform.pathSeparator;
    final data = List.generate(5 * 1024 * 1024 + 3, (i) => i % 251);
    final up = await File('${root.path}${s}up.bin').writeAsBytes(data);
    final down = await File('${root.path}${s}down.bin').writeAsBytes(data);

    final token = newServerToken();
    final server = DesktopServer(
      token: token,
      deviceName: 'first',
      certificate: certificate,
      receiveFolder: there,
    );
    final port = await server.start(port: 0);
    final errors = <String>[];
    final link = ComputerLink(
      computerPairing(
        '127.0.0.1:$port',
        computerCode(token, certificate.fingerprint),
      )!,
      deviceName: 'second',
      folder: here,
      onChanged: () {},
      onError: errors.add,
    );
    unawaited(link.session.start());
    for (var i = 0; i < 100; i++) {
      if (link.session.state == LinkState.connected) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(link.session.serverName, 'first');

    await link.send([up.path]);
    expect(await File('${there.path}${s}up.bin').readAsBytes(), data);

    expect(await server.sendFile(await DiskFile.open(down.path)), isTrue);
    expect(await File('${here.path}${s}down.bin').readAsBytes(), data);
    expect(errors, isEmpty);

    link.close();
    await server.stop();
    await root.delete(recursive: true);
  });
}
