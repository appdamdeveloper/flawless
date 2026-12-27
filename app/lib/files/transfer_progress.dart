/// The state of one file transfer, for the progress bar.
class TransferProgress {
  const TransferProgress({
    required this.name,
    required this.size,
    required this.bytes,
    required this.elapsed,
    this.done = false,
    this.waiting = false,
    this.error,
    this.path,
  });

  /// Where a received file was saved, when it is known.
  final String? path;

  final String name;
  final int size;

  /// Bytes moved so far.
  final int bytes;
  final Duration elapsed;
  final bool done;

  /// The link is down; the transfer continues when it returns.
  final bool waiting;
  final String? error;

  bool get finished => done || error != null;

  double get fraction => size == 0 ? (done ? 1 : 0) : bytes / size;

  /// Megabytes per second (1 MB = 1,000,000 bytes).
  double get speed =>
      elapsed.inMicroseconds == 0 ? 0 : bytes / elapsed.inMicroseconds;
}
