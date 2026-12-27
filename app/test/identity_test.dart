import 'dart:io';

import 'package:flawless/server/identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps the same identity until it is forgotten', () {
    final folder = Directory.systemTemp.createTempSync('identity');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/identity.json');

    final first = Identity.load(file);
    final again = Identity.load(file);
    expect(again.token, first.token);
    expect(again.certificate.fingerprint, first.certificate.fingerprint);

    expect(Identity.forget(file), isTrue);
    expect(Identity.load(file).token, isNot(first.token));
  });
}
