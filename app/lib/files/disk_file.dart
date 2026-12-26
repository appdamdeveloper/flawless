import 'dart:io';
import 'dart:typed_data';

import 'file_source.dart';

/// A file on the computer's disk.
class DiskFile implements FileSource {
  DiskFile._(this.name, this.size, this._file);

  @override
  final String name;

  @override
  final int size;

  final RandomAccessFile _file;

  static Future<DiskFile> open(String path) async {
    final file = await File(path).open();
    final name = path.split(RegExp(r'[/\\]')).last;
    return DiskFile._(name, await file.length(), file);
  }

  @override
  Future<Uint8List> read(int max) => _file.read(max);

  @override
  Future<void> close() => _file.close();
}
