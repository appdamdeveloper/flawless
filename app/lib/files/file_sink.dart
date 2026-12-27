import 'package:flutter/services.dart';

/// A file that is received, written piece by piece.
abstract class FileSink {
  Future<void> create(String name);

  Future<void> write(Uint8List data);

  /// Returns the name that the file is saved with.
  Future<String> finish();

  /// Deletes the file if [finish] did not run.
  Future<void> discard();
}

/// Opens the phone's Downloads.
Future<void> showDownloads() =>
    const MethodChannel('flawless/files').invokeMethod<void>('showDownloads');

/// A file in Downloads/Flawless on the phone (see MainActivity.kt).
class DownloadFile implements FileSink {
  static const _channel = MethodChannel('flawless/files');

  @override
  Future<void> create(String name) =>
      _channel.invokeMethod<void>('create', name);

  @override
  Future<void> write(Uint8List data) =>
      _channel.invokeMethod<void>('write', data);

  @override
  Future<String> finish() async =>
      (await _channel.invokeMethod<String>('finish'))!;

  @override
  Future<void> discard() => _channel.invokeMethod<void>('discard');
}
