import 'dart:typed_data';

import 'package:flawless/protocol/frame_codec.dart';
import 'package:flawless/protocol/messages.dart';
import 'package:flutter_test/flutter_test.dart';

final throwsProtocol = throwsA(isA<ProtocolException>());

Message roundTrip(Message message) {
  final frames = FrameDecoder().add(message.toFrame().encode());
  return Message.fromFrame(frames.single);
}

void main() {
  test('all messages survive a round trip', () {
    final messages = <Message>[
      const Hello(token: 't', deviceName: 'phone', channel: ChannelKind.files),
      const Welcome('laptop'),
      const Reject('bad token'),
      const Ping(1),
      const Pong(1),
      const TextUpdate(text: 'مرحبا\nprint("hi"); 🚀', revision: 7),
    ];
    for (final message in messages) {
      final decoded = roundTrip(message);
      expect(decoded.runtimeType, message.runtimeType);
      expect(decoded.toFrame().meta, message.toFrame().meta);
    }
  });

  test('decodes byte by byte', () {
    final bytes = [
      ...const Ping(1).toFrame().encode(),
      ...const Pong(2).toFrame().encode(),
    ];
    final decoder = FrameDecoder();
    final frames = [
      for (final b in bytes) ...decoder.add([b]),
    ];
    expect(frames.map((f) => f.type), [Ping.typeId, Pong.typeId]);
  });

  test('keeps large binary data intact', () {
    final data = Uint8List.fromList(
      List.generate(1024 * 1024, (i) => i % 251),
    );
    final bytes = Frame(100, {'offset': 0}, data).encode();
    final three = [...bytes, ...bytes, ...bytes];
    final decoder = FrameDecoder();
    final frames = <Frame>[];
    for (var i = 0; i < three.length; i += 65000) {
      final end = i + 65000 < three.length ? i + 65000 : three.length;
      frames.addAll(decoder.add(three.sublist(i, end)));
    }
    expect(frames.length, 3);
    for (final frame in frames) {
      expect(frame.data, data);
    }
  });

  test('rejects bad input', () {
    expect(() => FrameDecoder().add([255, 255, 255, 255]), throwsProtocol);
    expect(() => FrameDecoder().add([0, 0, 0, 1, 0]), throwsProtocol);
    expect(
      () => FrameDecoder().add([0, 0, 0, 6, 1, 0, 0, 0, 1, 0x7B]),
      throwsProtocol,
    );
    expect(() => Message.fromFrame(Frame(200)), throwsProtocol);
    expect(() => Message.fromFrame(Frame(Ping.typeId)), throwsProtocol);
  });

  test('refuses to encode an oversized frame', () {
    final frame = Frame(100, {}, Uint8List(maxBodyBytes));
    expect(frame.encode, throwsProtocol);
  });
}
