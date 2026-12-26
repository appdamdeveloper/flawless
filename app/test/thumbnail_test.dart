import 'dart:typed_data';

import 'package:flawless/client/thumbnails.dart';
import 'package:flawless/protocol/frame_codec.dart';
import 'package:flawless/protocol/messages.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the picture survives a round trip', () {
    final sent = ThumbResult(3, Uint8List.fromList([1, 2, 3]));
    final frames = FrameDecoder().add(sent.toFrame().encode());
    final got = Message.fromFrame(frames.single) as ThumbResult;
    expect(got.id, 3);
    expect(got.data, [1, 2, 3]);
  });

  test('answers empty for a bad path or a failure', () async {
    Future<Uint8List?> ok(String path) async => Uint8List.fromList([9]);
    Future<Uint8List?> broken(String path) async => throw Exception('x');
    final good = await phoneThumb(const ThumbRequest(1, 'a.jpg'), make: ok);
    final bad = await phoneThumb(const ThumbRequest(2, '../a.jpg'), make: ok);
    final failed = await phoneThumb(
      const ThumbRequest(3, 'a.jpg'),
      make: broken,
    );
    expect(good.data, [9]);
    expect(bad.data, isEmpty);
    expect(failed.data, isEmpty);
  });
}
