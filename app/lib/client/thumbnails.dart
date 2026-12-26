import 'package:flutter/services.dart';

import '../protocol/messages.dart';

const _channel = MethodChannel('flawless/thumbs');

Future<Uint8List?> _androidThumb(String path) =>
    _channel.invokeMethod<Uint8List>('make', path);

/// Never fails: the answer is empty when there is no picture.
Future<ThumbResult> phoneThumb(
  ThumbRequest request, {
  String root = '/storage/emulated/0',
  Future<Uint8List?> Function(String path) make = _androidThumb,
}) async {
  final parts = request.path.split('/').where((p) => p.isNotEmpty).toList();
  Uint8List? data;
  if (parts.isNotEmpty && !parts.contains('..')) {
    try {
      data = await make([root, ...parts].join('/'));
    } catch (_) {
      // A broken file or no permission: the computer keeps its icon.
    }
  }
  return ThumbResult(request.id, data ?? Uint8List(0));
}
