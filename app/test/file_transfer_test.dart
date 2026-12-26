import 'dart:io';
import 'dart:typed_data';

import 'package:flawless/client/file_sender.dart';
import 'package:flawless/files/file_source.dart';
import 'package:flawless/files/transfer_progress.dart';
import 'package:flawless/security/server_certificate.dart';
import 'package:flawless/server/desktop_server.dart';
import 'package:flawless/server/file_receiver.dart';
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
  final certificate = ServerCertificate.generate();
  late Directory folder;
  late DesktopServer server;
  late PairingInfo info;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('flawless');
    server = DesktopServer(
      token: 'secret',
      deviceName: 'pc',
      certificate: certificate,
      receiveFolder: folder,
    );
    info = PairingInfo(
      ips: ['127.0.0.1'],
      port: await server.start(port: 0),
      token: 'secret',
      fingerprint: certificate.fingerprint,
    );
  });

  tearDown(() async {
    await server.stop();
    await folder.delete(recursive: true);
  });

  Future<TransferProgress> send(String name, Uint8List bytes) async {
    late TransferProgress last;
    await FileSender(info, ip: '127.0.0.1', deviceName: 'phone')
        .send(MemorySource(name, bytes), (p) => last = p);
    return last;
  }

  File saved(String name) => File('${folder.path}/$name');

  test('saves a large file without changes', () async {
    final bytes = Uint8List.fromList(
      List.generate(5 * 1024 * 1024 + 123, (i) => i % 251),
    );
    expect((await send('photo.jpg', bytes)).done, isTrue);
    expect(await saved('photo.jpg').readAsBytes(), bytes);
    expect(saved('photo.jpg.part').existsSync(), isFalse);
  });

  test('keeps both files with the same name', () async {
    await send('a.txt', Uint8List.fromList([1]));
    await send('a.txt', Uint8List.fromList([2]));
    expect(await saved('a.txt').readAsBytes(), [1]);
    expect(await saved('a (1).txt').readAsBytes(), [2]);
  });

  test('saves an empty file', () async {
    expect((await send('empty', Uint8List(0))).done, isTrue);
    expect(saved('empty').lengthSync(), 0);
  });

  test('removes folders and bad characters from names', () {
    expect(safeName(r'..\..\x?.exe'), '.._.._x_.exe');
    expect(safeName('CON.txt'), '_CON.txt');
    expect(safeName('..'), 'file');
  });
}
