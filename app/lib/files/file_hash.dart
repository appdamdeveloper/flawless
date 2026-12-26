import 'package:crypto/crypto.dart';

/// SHA-256 of a file that arrives piece by piece, in order.
class FileHash {
  final _result = _Result();
  late final _input = sha256.startChunkedConversion(_result);

  void add(List<int> data) => _input.add(data);

  /// The hash in hex. Call it once, after the last piece.
  String close() {
    _input.close();
    return _result.digest!.toString();
  }
}

class _Result implements Sink<Digest> {
  Digest? digest;

  @override
  void add(Digest data) => digest = data;

  @override
  void close() {}
}
