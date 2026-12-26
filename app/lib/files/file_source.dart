import 'package:flutter/services.dart';

/// A file to send, read piece by piece.
abstract class FileSource {
  String get name;
  int get size;

  /// Returns at most [max] bytes, and an empty list at the end.
  Future<Uint8List> read(int max);

  Future<void> close();
}

/// A file chosen in the picker, not opened yet.
class PickedInfo {
  const PickedInfo(this.uri);

  final String uri;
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

  /// Lets the user choose files. Returns an empty list if nothing is chosen.
  static Future<List<PickedInfo>> choose() async {
    final list = await _channel.invokeListMethod<Map<Object?, Object?>>('pick');
    return [
      for (final info in list ?? const <Map<Object?, Object?>>[])
        PickedInfo(info['uri']! as String),
    ];
  }

  /// Opens one chosen file. Only one can be open at a time.
  static Future<PickedFile> open(PickedInfo chosen) async {
    final info = await _channel.invokeMapMethod<String, Object?>(
      'open',
      chosen.uri,
    );
    return PickedFile._(info!['name']! as String, info['size']! as int);
  }

  @override
  Future<Uint8List> read(int max) async =>
      (await _channel.invokeMethod<Uint8List>('read', max))!;

  @override
  Future<void> close() => _channel.invokeMethod<void>('close');
}
