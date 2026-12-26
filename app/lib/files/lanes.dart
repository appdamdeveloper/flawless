import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import 'resume.dart';

/// Connections that carry one file (the main one is the first).
const laneCount = 4;
const laneChunkSize = 1024 * 1024;

/// Smaller files use the main connection only.
bool worthLanes(int bytes) => bytes > laneCount * laneChunkSize;

/// Sends chunks on whichever connection is free.
class LaneWriter {
  LaneWriter(this.lanes);

  final List<Socket> lanes;
  final _busy = <Socket, ({int offset, Future<void> flush})>{};
  Object? _error;

  /// How far ahead of the slowest chunk we go. It limits the memory that the
  /// receiver needs to put the chunks in order.
  static const _window = 8 * laneChunkSize;

  Future<void> send(FileChunk chunk, void Function() onSent) async {
    while (_error == null &&
        _busy.isNotEmpty &&
        (_busy.length == lanes.length ||
            _busy.values.any((b) => chunk.offset - b.offset >= _window))) {
      await Future.any(_busy.values.map((b) => b.flush));
    }
    _check();
    final lane = lanes.firstWhere((s) => !_busy.containsKey(s));
    lane.add(chunk.toFrame().encode());
    _busy[lane] = (
      offset: chunk.offset,
      flush: lane.flush().timeout(stallTimeout).then(
        (_) {
          _busy.remove(lane);
          onSent();
        },
        onError: (Object e) {
          _busy.remove(lane);
          _error ??= e;
        },
      ),
    );
  }

  /// Waits for every chunk to leave.
  Future<void> drain() async {
    while (_busy.isNotEmpty) {
      await Future.any(_busy.values.map((b) => b.flush));
    }
    _check();
  }

  void _check() {
    if (_error != null) throw const SocketException('a connection failed');
  }
}

/// Puts chunks from several connections back in order.
class Reorder {
  final _pending = <int, Uint8List>{};

  /// [next] is the number of bytes written. Returns the chunks to write now.
  List<Uint8List> add(int offset, Uint8List data, int next) {
    // Old chunks can arrive again after a reconnect.
    if (data.isEmpty || offset < next) return const [];
    _pending[offset] = data;
    if (_pending.length > 32) {
      throw const ProtocolException('too many chunks out of order');
    }
    final ready = <Uint8List>[];
    var at = next;
    for (var d = _pending.remove(at); d != null; d = _pending.remove(at)) {
      ready.add(d);
      at += d.length;
    }
    return ready;
  }
}
