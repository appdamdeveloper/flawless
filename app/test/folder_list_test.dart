import 'dart:io';

import 'package:flawless/client/folder_list.dart';
import 'package:flawless/protocol/messages.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lists folders first and refuses ".."', () async {
    final root = await Directory.systemTemp.createTemp('list');
    addTearDown(() => root.delete(recursive: true));
    await File('${root.path}/a.txt').writeAsString('abc');
    await Directory('${root.path}/z').create();
    Future<ListResult> list(String path) => listPhoneFolder(
      ListRequest(1, path),
      root: root.path,
      allowed: () async => true,
    );
    final result = await list('');
    expect(result.entries.map((e) => e.name), ['z', 'a.txt']);
    expect(result.entries.last.size, 3);
    expect((await list('../x')).error, isNotEmpty);
  });
}
