import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../protocol/messages.dart';

/// Thumbnails that the computer asked for and still waits for.
class ThumbRequests {
  final _waiting = <int, Completer<Uint8List>>{};
  int _id = 0;

  /// Empty when there is no picture or the phone did not answer in time.
  Future<Uint8List> ask(Socket phone, String path) {
    final id = ++_id;
    final answer = _waiting[id] = Completer<Uint8List>();
    phone.add(ThumbRequest(id, path).toFrame().encode());
    return answer.future
        .timeout(const Duration(seconds: 15), onTimeout: () => Uint8List(0))
        .whenComplete(() => _waiting.remove(id));
  }

  void answer(ThumbResult result) {
    final answer = _waiting[result.id];
    if (answer != null && !answer.isCompleted) answer.complete(result.data);
  }
}
