import 'dart:async';
import 'dart:io';

/// Extra connections of downloads, waiting for their transfer to take them.
class LaneRoom {
  final _lanes = <String, List<Socket>>{};
  final _waiting = <String, void Function()>{};

  void join(String key, Socket socket) {
    (_lanes[key] ??= []).add(socket);
    _waiting[key]?.call();
  }

  void leave(Socket socket) {
    for (final list in _lanes.values) {
      list.remove(socket);
    }
    _lanes.removeWhere((_, list) => list.isEmpty);
  }

  /// Waits a short time for [count] connections.
  Future<List<Socket>> take(String key, int count) async {
    final ready = Completer<void>();
    void check() {
      if ((_lanes[key]?.length ?? 0) >= count && !ready.isCompleted) {
        ready.complete();
      }
    }

    _waiting[key] = check;
    check();
    await ready.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    _waiting.remove(key);
    return _lanes.remove(key) ?? [];
  }
}
