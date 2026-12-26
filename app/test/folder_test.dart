import 'dart:io';
import 'dart:typed_data';

import 'package:flawless/client/file_sender.dart';
import 'package:flawless/files/file_source.dart';
import 'package:flawless/security/server_certificate.dart';
import 'package:flawless/server/desktop_server.dart';
import 'package:flawless/server/folder_files.dart';
import 'package:flawless/server/pairing.dart';
import 'package:flutter_test/flutter_test.dart';

class MemorySource implements FileSource {
  MemorySource(this.name, this.bytes);

  @override
  final String name;
  final Uint8List bytes;
  int _offset = 0;

  @override
  int get size => bytes.length;

  @override
  Future<Uint8List> read(int max) async {
    final end = _offset + max < size ? _offset + max : size;
    final chunk = bytes.sublist(_offset, end);
    _offset = end;
    return chunk;
  }

  @override
  Future<void> rewind() async => _offset = 0;

  @override
  Future<void> close() async {}
}

void main() {
  late Directory temp;

  setUp(() async => temp = await Directory.systemTemp.createTemp('flawless'));
  tearDown(() => temp.delete(recursive: true));

  test('lists a folder with its inner folders', () async {
    await File('${temp.path}/Trip/Day 1/a.txt').create(recursive: true);
    await File('${temp.path}/Trip/b.txt').create();

    final files = await listFiles('${temp.path}/Trip');

    expect(
      files.map((f) => f.name),
      unorderedEquals(['Trip/Day 1/a.txt', 'Trip/b.txt']),
    );
  });

  test('saves files inside folders and never outside', () async {
    final certificate = ServerCertificate.generate();
    final received = Directory('${temp.path}/in');
    final server = DesktopServer(
      token: 'secret',
      deviceName: 'pc',
      certificate: certificate,
      receiveFolder: received,
    );
    final info = PairingInfo(
      ips: ['127.0.0.1'],
      port: await server.start(port: 0),
      token: 'secret',
      fingerprint: certificate.fingerprint,
    );
    Future<void> send(String name) =>
        FileSender(info, ip: '127.0.0.1', deviceName: 'phone')
            .send(MemorySource(name, Uint8List.fromList([7])), (_) {});

    await send('Trip/Day 1/a.txt');
    await send('Trip/Day 1/a.txt');
    await send('../../evil.txt');

    File saved(String name) => File('${received.path}/$name');
    expect(saved('Trip/Day 1/a.txt').readAsBytesSync(), [7]);
    expect(saved('Trip/Day 1/a (1).txt').existsSync(), isTrue);
    expect(saved('file/file/evil.txt').existsSync(), isTrue);

    await server.stop();
  });
}
