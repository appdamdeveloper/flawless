import 'dart:io';
import 'dart:typed_data';

import '../server/file_receiver.dart';
import 'file_sink.dart';

/// A downloaded file on the computer. It is "name.part" until it is complete.
class DesktopSink implements FileSink {
  DesktopSink(this.folder);

  final Directory folder;

  List<String> _parts = const ['file'];
  late Directory _target;
  File? _part;
  RandomAccessFile? _file;

  @override
  Future<void> create(String name) async {
    _parts = safeParts(name);
    _target = Directory(
      [folder.path, ..._parts.take(_parts.length - 1)]
          .join(Platform.pathSeparator),
    );
    await _target.create(recursive: true);
    final part = freeFile(_target, '${_parts.last}.part');
    _part = part;
    _file = await part.open(mode: FileMode.write);
  }

  @override
  Future<void> write(Uint8List data) => _file!.writeFrom(data);

  @override
  Future<String> finish() async {
    await _file!.close();
    _file = null;
    final saved = freeFile(_target, _parts.last);
    await _part!.rename(saved.path);
    _part = null;
    return [
      ..._parts.take(_parts.length - 1),
      saved.uri.pathSegments.last,
    ].join('/');
  }

  @override
  Future<void> discard() async {
    await _file?.close();
    _file = null;
    await _part?.delete();
    _part = null;
  }
}
