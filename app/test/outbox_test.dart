import 'dart:io';

import 'package:flawless/server/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('remembers the receive folder', () {
    final temp = Directory.systemTemp.createTempSync('flawless');
    addTearDown(() => temp.deleteSync(recursive: true));
    final settings = Settings(File('${temp.path}/sub/folder.txt'));

    settings.saveReceiveFolder(temp);

    expect(settings.loadReceiveFolder().path, temp.path);
  });
}
