import 'dart:typed_data';

import 'frame_codec.dart';

/// Each kind uses its own TCP connection.
enum ChannelKind { control, files, video }

sealed class Message {
  const Message();

  Frame toFrame();

  static Message fromFrame(Frame frame) {
    final m = frame.meta;
    return switch (frame.type) {
      Hello.typeId => Hello(
          version: _field<int>(m, 'version'),
          token: _field<String>(m, 'token'),
          deviceName: _field<String>(m, 'deviceName'),
          channel: _channel(_field<String>(m, 'channel')),
        ),
      Welcome.typeId => Welcome(_field<String>(m, 'deviceName')),
      Reject.typeId => Reject(_field<String>(m, 'reason')),
      Ping.typeId => Ping(_field<int>(m, 'id')),
      Pong.typeId => Pong(_field<int>(m, 'id')),
      TextUpdate.typeId => TextUpdate(
          text: _field<String>(m, 'text'),
          revision: _field<int>(m, 'revision'),
        ),
      FileOffer.typeId => FileOffer(
          name: _field<String>(m, 'name'),
          size: _size(_field<int>(m, 'size')),
        ),
      FileChunk.typeId => FileChunk(frame.data),
      FileResult.typeId => FileResult(_field<bool>(m, 'ok')),
      FileReady.typeId => FileReady(_field<int>(m, 'id')),
      FileRequest.typeId => FileRequest(_field<int>(m, 'id')),
      FileDigest.typeId => FileDigest(_field<String>(m, 'sha256')),
      _ => throw ProtocolException('unknown type: ${frame.type}'),
    };
  }

  static T _field<T>(Map<String, dynamic> meta, String key) {
    final value = meta[key];
    if (value is T) return value;
    throw ProtocolException('bad field: $key');
  }

  static int _size(int size) {
    if (size >= 0) return size;
    throw const ProtocolException('bad size');
  }

  static ChannelKind _channel(String name) {
    for (final kind in ChannelKind.values) {
      if (kind.name == name) return kind;
    }
    throw ProtocolException('unknown channel: $name');
  }
}

/// First message on every connection (client to server).
class Hello extends Message {
  const Hello({
    required this.token,
    required this.deviceName,
    required this.channel,
    this.version = protocolVersion,
  });

  static const int typeId = 1;
  final int version;
  final String token;
  final String deviceName;
  final ChannelKind channel;

  @override
  Frame toFrame() => Frame(typeId, {
        'version': version,
        'token': token,
        'deviceName': deviceName,
        'channel': channel.name,
      });
}

class Welcome extends Message {
  const Welcome(this.deviceName);

  static const int typeId = 2;
  final String deviceName;

  @override
  Frame toFrame() => Frame(typeId, {'deviceName': deviceName});
}

class Reject extends Message {
  const Reject(this.reason);

  static const int typeId = 3;
  final String reason;

  @override
  Frame toFrame() => Frame(typeId, {'reason': reason});
}

class Ping extends Message {
  const Ping(this.id);

  static const int typeId = 4;
  final int id;

  @override
  Frame toFrame() => Frame(typeId, {'id': id});
}

class Pong extends Message {
  const Pong(this.id);

  static const int typeId = 5;
  final int id;

  @override
  Frame toFrame() => Frame(typeId, {'id': id});
}

/// The whole content of the shared text box.
class TextUpdate extends Message {
  const TextUpdate({required this.text, required this.revision});

  static const int typeId = 6;
  final String text;
  final int revision;

  @override
  Frame toFrame() => Frame(typeId, {'text': text, 'revision': revision});
}

/// Files channel: the file that the other side is about to send.
class FileOffer extends Message {
  const FileOffer({required this.name, required this.size});

  static const int typeId = 7;
  final String name;
  final int size;

  @override
  Frame toFrame() => Frame(typeId, {'name': name, 'size': size});
}

/// The next piece of the offered file.
class FileChunk extends Message {
  const FileChunk(this.data);

  static const int typeId = 8;
  final Uint8List data;

  @override
  Frame toFrame() => Frame(typeId, const {}, data);
}

/// The receiver's answer: whether the file is saved.
class FileResult extends Message {
  const FileResult(this.ok);

  static const int typeId = 9;
  final bool ok;

  @override
  Frame toFrame() => Frame(typeId, {'ok': ok});
}

/// Control channel, computer to phone: a file is waiting.
class FileReady extends Message {
  const FileReady(this.id);

  static const int typeId = 10;
  final int id;

  @override
  Frame toFrame() => Frame(typeId, {'id': id});
}

/// Files channel, phone to computer: send me that file.
class FileRequest extends Message {
  const FileRequest(this.id);

  static const int typeId = 11;
  final int id;

  @override
  Frame toFrame() => Frame(typeId, {'id': id});
}

/// Files channel, after the last chunk: the SHA-256 of the whole file (hex).
class FileDigest extends Message {
  const FileDigest(this.digest);

  static const int typeId = 12;
  final String digest;

  @override
  Frame toFrame() => Frame(typeId, {'sha256': digest});
}
