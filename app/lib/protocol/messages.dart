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
          id: _field<String>(m, 'id'),
          pull: _field<int>(m, 'pull'),
        ),
      FileChunk.typeId => FileChunk(
          frame.data,
          _size(_field<int>(m, 'offset')),
        ),
      FileJoin.typeId => FileJoin(_field<String>(m, 'key')),
      FileGo.typeId => FileGo(
          _field<String>(m, 'key'),
          _size(_field<int>(m, 'count')),
        ),
      FileResult.typeId => FileResult(_field<bool>(m, 'ok')),
      FileReady.typeId => FileReady(_field<int>(m, 'id')),
      FileRequest.typeId => FileRequest(
          _field<int>(m, 'id'),
          _size(_field<int>(m, 'offset')),
        ),
      FileResume.typeId => FileResume(_size(_field<int>(m, 'offset'))),
      FileDigest.typeId => FileDigest(_field<String>(m, 'sha256')),
      ListRequest.typeId => ListRequest(
          _field<int>(m, 'id'),
          _field<String>(m, 'path'),
        ),
      ListResult.typeId => ListResult(
          _field<int>(m, 'id'),
          _field<List<dynamic>>(m, 'entries').map(PhoneEntry.fromJson).toList(),
          _field<String>(m, 'error'),
        ),
      PullRequest.typeId => PullRequest(
          _field<String>(m, 'path'),
          _field<int>(m, 'id'),
        ),
      ThumbRequest.typeId => ThumbRequest(
          _field<int>(m, 'id'),
          _field<String>(m, 'path'),
        ),
      ThumbResult.typeId => ThumbResult(_field<int>(m, 'id'), frame.data),
      VideoFrame.typeId => VideoFrame(
          frame.data,
          key: _field<bool>(m, 'key'),
          width: _size(_field<int>(m, 'w')),
          height: _size(_field<int>(m, 'h')),
        ),
      RemoteInput.typeId => RemoteInput(
          _field<String>(m, 'action'),
          points: _points(_field<List<dynamic>>(m, 'points')),
          ms: _size(_field<int>(m, 'ms')),
        ),
      _ => throw ProtocolException('unknown type: ${frame.type}'),
    };
  }

  static T _field<T>(Map<String, dynamic> meta, String key) {
    final value = meta[key];
    if (value is T) return value;
    throw ProtocolException('bad field: $key');
  }

  static List<double> _points(List<dynamic> values) {
    if (values.length.isOdd || values.length > 2 * RemoteInput.maxPoints) {
      throw const ProtocolException('bad points');
    }
    return [
      for (final value in values)
        value is num
            ? value.toDouble()
            : throw const ProtocolException('bad points'),
    ];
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
  const FileOffer({
    required this.name,
    required this.size,
    this.id = '',
    this.pull = 0,
  });

  /// The [PullRequest] that this file answers, or 0.
  final int pull;

  static const int typeId = 7;
  final String name;
  final int size;

  /// The same on every retry of one upload, so that it can continue.
  final String id;

  @override
  Frame toFrame() => Frame(
    typeId,
    {'name': name, 'size': size, 'id': id, 'pull': pull},
  );
}

/// The next piece of the offered file.
class FileChunk extends Message {
  const FileChunk(this.data, [this.offset = 0]);

  /// Where the piece starts in the file.
  final int offset;

  static const int typeId = 8;
  final Uint8List data;

  @override
  Frame toFrame() => Frame(typeId, {'offset': offset}, data);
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

/// Files channel, phone to computer: send me that file from [offset].
class FileRequest extends Message {
  const FileRequest(this.id, [this.offset = 0]);

  static const int typeId = 11;
  final int id;

  /// Bytes that the phone already has.
  final int offset;

  @override
  Frame toFrame() => Frame(typeId, {'id': id, 'offset': offset});
}

/// Files channel, computer to phone, after FileOffer: send from [offset].
class FileResume extends Message {
  const FileResume(this.offset);

  static const int typeId = 13;
  final int offset;

  @override
  Frame toFrame() => Frame(typeId, {'offset': offset});
}

/// Files channel, after the last chunk: the SHA-256 of the whole file (hex).
class FileDigest extends Message {
  const FileDigest(this.digest);

  static const int typeId = 12;
  final String digest;

  @override
  Frame toFrame() => Frame(typeId, {'sha256': digest});
}

/// First message after Welcome on an extra connection of a transfer.
class FileJoin extends Message {
  const FileJoin(this.key);

  static const int typeId = 14;
  final String key;

  @override
  Frame toFrame() => Frame(typeId, {'key': key});
}

/// Phone to computer on a download: [count] extra connections joined [key].
class FileGo extends Message {
  const FileGo(this.key, this.count);

  static const int typeId = 15;
  final String key;
  final int count;

  @override
  Frame toFrame() => Frame(typeId, {'key': key, 'count': count});
}

/// Control channel, computer to phone: what is in this folder?
class ListRequest extends Message {
  const ListRequest(this.id, this.path);

  static const int typeId = 16;
  final int id;

  /// Relative to the phone's storage, parts joined by "/". Empty is the root.
  final String path;

  @override
  Frame toFrame() => Frame(typeId, {'id': id, 'path': path});
}

class PhoneEntry {
  const PhoneEntry(this.name, {required this.isFolder, this.size = 0});

  static PhoneEntry fromJson(Object? json) {
    if (json case {'n': String n, 'd': bool d, 's': int s}) {
      return PhoneEntry(n, isFolder: d, size: s);
    }
    throw const ProtocolException('bad entry');
  }

  final String name;
  final bool isFolder;
  final int size;

  Map<String, Object> toJson() => {'n': name, 'd': isFolder, 's': size};
}

/// The answer to a [ListRequest]. [error] is empty when it worked.
class ListResult extends Message {
  const ListResult(this.id, this.entries, [this.error = '']);

  static const int typeId = 17;
  final int id;
  final List<PhoneEntry> entries;
  final String error;

  @override
  Frame toFrame() => Frame(typeId, {
    'id': id,
    'entries': [for (final entry in entries) entry.toJson()],
    'error': error,
  });
}

/// Control channel, computer to phone: upload this file or folder to me.
class PullRequest extends Message {
  const PullRequest(this.path, [this.id = 0]);

  /// The uploaded files carry it back in [FileOffer.pull].
  final int id;

  static const int typeId = 18;

  /// Relative to the phone's storage, like [ListRequest.path].
  final String path;

  @override
  Frame toFrame() => Frame(typeId, {'path': path, 'id': id});
}

/// Control channel, computer to phone: a small picture of this file, please.
class ThumbRequest extends Message {
  const ThumbRequest(this.id, this.path);

  static const int typeId = 19;
  final int id;

  /// Relative to the phone's storage, like [ListRequest.path].
  final String path;

  @override
  Frame toFrame() => Frame(typeId, {'id': id, 'path': path});
}

/// The answer to a [ThumbRequest]: a JPEG, or empty when there is none.
class ThumbResult extends Message {
  const ThumbResult(this.id, this.data);

  static const int typeId = 20;
  final int id;
  final Uint8List data;

  @override
  Frame toFrame() => Frame(typeId, {'id': id}, data);
}

/// Video channel, phone to computer: one H.264 picture (Annex B).
/// A key frame starts with SPS and PPS.
class VideoFrame extends Message {
  const VideoFrame(
    this.data, {
    required this.key,
    required this.width,
    required this.height,
  });

  static const int typeId = 21;
  final Uint8List data;
  final bool key;
  final int width;
  final int height;

  @override
  Frame toFrame() =>
      Frame(typeId, {'key': key, 'w': width, 'h': height}, data);
}

/// Control channel, computer to phone: a touch or a button.
class RemoteInput extends Message {
  const RemoteInput(this.action, {this.points = const [], this.ms = 0});

  static const int typeId = 22;
  static const int maxPoints = 200;

  /// "gesture", "back", "home" or "recents".
  final String action;

  /// x, y pairs of a gesture, from 0 to 1 inside the video picture.
  final List<double> points;

  /// How long the gesture took.
  final int ms;

  @override
  Frame toFrame() =>
      Frame(typeId, {'action': action, 'points': points, 'ms': ms});
}
