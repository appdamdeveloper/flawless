import 'dart:math';

import 'file_hash.dart';
import 'file_source.dart';

/// A link with no progress for this long is dead.
const stallTimeout = Duration(seconds: 10);

/// How long an interrupted transfer can wait to continue.
const defaultResumeWindow = Duration(minutes: 2);

/// Reads and hashes the part that the other side already has.
/// [keepAlive] runs from time to time, because this can be slow.
/// Returns false if the file is now shorter than [offset].
Future<bool> skipSent(
  FileSource source,
  int offset,
  FileHash hash,
  Future<void> Function() keepAlive,
) async {
  var done = 0;
  var count = 0;
  while (done < offset) {
    final chunk = await source.read(min(1024 * 1024, offset - done));
    if (chunk.isEmpty) return false;
    hash.add(chunk);
    done += chunk.length;
    if (++count % 8 == 0) await keepAlive();
  }
  return true;
}
