import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flawless/files/file_hash.dart';
import 'package:flawless/protocol/messages.dart';
import 'package:flawless/server/file_receiver.dart';
import 'package:flutter_test/flutter_test.dart';

// SHA-256 of "abc".
const _abc =
    'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';

void main() {
  late Directory folder;

  setUp(() async => folder = await Directory.systemTemp.createTemp('flawless'));
  tearDown(() => folder.delete(recursive: true));

  Future<FileResult?> receive(String digest) async {
    final receiver = FileReceiver(folder);
    final data = Uint8List.fromList(utf8.encode('abc'));
    await receiver.add(FileOffer(name: 'a.txt', size: data.length));
    expect(await receiver.add(FileChunk(data)), isNull);
    return receiver.add(FileDigest(digest));
  }

  test('hashes a file in pieces', () {
    final hash = FileHash()
      ..add(utf8.encode('a'))
      ..add(utf8.encode('bc'));
    expect(hash.close(), _abc);
  });

  test('keeps a file with the right hash', () async {
    expect((await receive(_abc))!.ok, isTrue);
    expect(File('${folder.path}/a.txt').readAsStringSync(), 'abc');
  });

  test('deletes a damaged file', () async {
    expect((await receive('0' * 64))!.ok, isFalse);
    expect(folder.listSync(), isEmpty);
  });
}
