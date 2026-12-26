import 'dart:convert';
import 'dart:typed_data';

/// Frame layout (big endian):
/// [u32 body length][u8 type][u32 meta length][meta JSON][binary data]
/// The body length counts everything after the first 4 bytes.
const int protocolVersion = 10;

/// Large enough for a 1 MB file chunk or a video frame.
const int maxBodyBytes = 4 * 1024 * 1024;

class ProtocolException implements Exception {
  const ProtocolException(this.message);

  final String message;

  @override
  String toString() => 'ProtocolException: $message';
}

class Frame {
  Frame(this.type, [this.meta = const {}, Uint8List? data])
      : data = data ?? Uint8List(0);

  final int type;
  final Map<String, dynamic> meta;
  final Uint8List data;

  Uint8List encode() {
    final metaBytes = utf8.encode(jsonEncode(meta));
    final bodyLength = 5 + metaBytes.length + data.length;
    if (bodyLength > maxBodyBytes) {
      throw const ProtocolException('frame too large');
    }
    final out = Uint8List(4 + bodyLength);
    final header = ByteData.sublistView(out);
    header.setUint32(0, bodyLength);
    header.setUint8(4, type);
    header.setUint32(5, metaBytes.length);
    final dataStart = 9 + metaBytes.length;
    out.setRange(9, dataStart, metaBytes);
    out.setRange(dataStart, out.length, data);
    return out;
  }
}

/// Rebuilds frames from TCP pieces of any size.
/// After a [ProtocolException] the connection must be closed.
class FrameDecoder {
  Uint8List _buffer = Uint8List(64 * 1024);
  int _start = 0;
  int _end = 0;

  List<Frame> add(List<int> chunk) {
    _append(chunk);
    final frames = <Frame>[];
    while (_end - _start >= 4) {
      final bodyLength = ByteData.sublistView(_buffer, _start).getUint32(0);
      if (bodyLength < 5 || bodyLength > maxBodyBytes) {
        throw ProtocolException('bad frame length: $bodyLength');
      }
      if (_end - _start < 4 + bodyLength) break;
      frames.add(_parse(_start + 4, bodyLength));
      _start += 4 + bodyLength;
    }
    return frames;
  }

  void _append(List<int> chunk) {
    final used = _end - _start;
    if (_end + chunk.length > _buffer.length) {
      var size = _buffer.length;
      while (size < used + chunk.length) {
        size *= 2;
      }
      final next = Uint8List(size);
      next.setRange(0, used, _buffer, _start);
      _buffer = next;
      _start = 0;
      _end = used;
    }
    _buffer.setRange(_end, _end + chunk.length, chunk);
    _end += chunk.length;
  }

  Frame _parse(int offset, int bodyLength) {
    final header = ByteData.sublistView(_buffer, offset);
    final type = header.getUint8(0);
    final metaLength = header.getUint32(1);
    if (metaLength > bodyLength - 5) {
      throw const ProtocolException('bad meta length');
    }
    final metaStart = offset + 5;
    final dataStart = metaStart + metaLength;
    final Object? meta;
    try {
      meta = jsonDecode(
        utf8.decode(Uint8List.sublistView(_buffer, metaStart, dataStart)),
      );
    } on FormatException {
      throw const ProtocolException('bad meta JSON');
    }
    if (meta is! Map<String, dynamic>) {
      throw const ProtocolException('meta is not an object');
    }
    // Copy the data, because the buffer is reused.
    final data = _buffer.sublist(dataStart, offset + bodyLength);
    return Frame(type, meta, data);
  }
}
