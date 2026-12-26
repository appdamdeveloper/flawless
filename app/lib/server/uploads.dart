import 'dart:async';

import '../protocol/messages.dart';
import 'file_receiver.dart';

/// Uploads by their id, so that a new connection can continue one.
class Uploads {
  Uploads(this.window);

  final Duration window;
  final _items = <String, _Upload>{};

  /// Returns the receiver for [id]: the earlier one if there is one, else
  /// [fresh]. The connection that had it before is closed with its [release].
  FileReceiver claim(
    String id,
    FileReceiver fresh, {
    required Object owner,
    required void Function() release,
    required void Function(FileResult result) reply,
  }) {
    final item = _items.putIfAbsent(id, () => _Upload(fresh));
    final old = item.release;
    item.expiry?.cancel();
    item.owner = owner;
    item.release = release;
    item.reply = reply;
    old?.call();
    return item.receiver;
  }

  bool has(String id) => _items.containsKey(id);

  /// A chunk from an extra connection. The answer goes on the main one.
  Future<void> add(String id, FileChunk chunk) async {
    final item = _items[id];
    final result = await item?.receiver.add(chunk);
    if (result != null) item!.reply?.call(result);
  }

  /// The connection ended. The partial file is kept for [window].
  void lost(String id, Object owner) {
    final item = _items[id];
    if (item == null || item.owner != owner) return;
    item.owner = null;
    item.release = null;
    item.reply = null;
    item.receiver.pause();
    item.expiry = Timer(window, () {
      _items.remove(id);
      // Does nothing if the file is already saved.
      item.receiver.abort();
    });
  }

  /// Deletes every partial file.
  Future<void> close() async {
    final items = _items.values.toList();
    _items.clear();
    for (final item in items) {
      item.expiry?.cancel();
      await item.receiver.abort();
    }
  }
}

class _Upload {
  _Upload(this.receiver);

  final FileReceiver receiver;
  Object? owner;
  void Function()? release;
  void Function(FileResult result)? reply;
  Timer? expiry;
}
