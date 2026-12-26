import 'package:flutter/services.dart';

/// A file to send, read piece by piece.
abstract class FileSource {
  String get name;
  int get size;

  /// Returns at most [max] bytes, and an empty list at the end.
  Future<Uint8List> read(int max);

  Future<void> close();
}

/// A file picked with the Android file picker (see MainActivity.kt).
/// It is read from its place, without a copy in the app cache.
class PickedFile implements FileSource {
  PickedFile._(this.name, this.size);

  static const _channel = MethodChannel('flawless/files');

  @override
  final String name;

  @override
  final int size;

  /// Returns null if the user picks nothing.
  static Future<PickedFile?> pick() async {
    final info = await _channel.invokeMapMethod<String, Object?>('pick');
    if (info == null) return null;
    return PickedFile._(info['name']! as String, info['size']! as int);
  }

  @override
  Future<Uint8List> read(int max) async =>
      (await _channel.invokeMethod<Uint8List>('read', max))!;

  @override
  Future<void> close() => _channel.invokeMethod<void>('close');
}
