import 'dart:async';
import 'dart:io';

import '../files/desktop_sink.dart';
import '../files/disk_file.dart';
import '../files/transfer_progress.dart';
import '../server/folder_files.dart';
import '../server/pairing.dart';
import 'connection_session.dart';
import 'file_downloader.dart';
import 'file_sender.dart';

/// This computer as a client of another computer: files in both directions.
/// The text box is in [session].
class ComputerLink {
  ComputerLink(
    PairingInfo info, {
    required String deviceName,
    required this.folder,
    required this.onChanged,
    required this.onError,
  }) {
    session = ConnectionSession(
      info,
      deviceName: deviceName,
      onChanged: onChanged,
    );
    session.onFile = (id) {
      // The next file can be announced before the last one has closed.
      _downloads = _downloads
          .then((_) => _receive(id))
          .catchError((Object _) {});
    };
  }

  late final ConnectionSession session;

  /// Where received files are saved.
  final Directory folder;
  final void Function() onChanged;
  final void Function(String message) onError;

  TransferProgress? sent;
  TransferProgress? received;

  final _files = <LocalFile>[];
  FileSender? _sender;
  FileDownloader? _downloader;
  Future<void> _downloads = Future.value();
  bool _sending = false;
  bool _closed = false;

  /// Changes on every cancel.
  int _round = 0;

  bool get sending => _sending;

  /// Files that did not start yet.
  int get waiting => _files.length;

  /// Takes files and folders, and sends them one after another.
  Future<void> send(Iterable<String> paths) async {
    final added = _round;
    for (final path in paths) {
      final found = await listFiles(
        path,
        onSkipped: (folder) => onError('Cannot read: $folder'),
      );
      if (added != _round || _closed) return;
      if (found.isEmpty) onError('No files in: $path');
      _files.addAll(found);
      onChanged();
    }
    if (_sending) return;
    _sending = true;
    while (_files.isNotEmpty) {
      final next = _files.removeAt(0);
      final round = _round;
      final DiskFile file;
      try {
        file = await DiskFile.open(next.path, name: next.name);
      } on FileSystemException {
        onError('Cannot open: ${next.path}');
        continue;
      }
      if (round != _round) {
        await file.close();
        continue;
      }
      final sender = _sender = FileSender(
        session.info,
        ip: _ip(),
        deviceName: session.deviceName,
        currentIp: _ip,
      );
      var ok = false;
      await sender.send(file, (progress) {
        ok = progress.done;
        sent = progress;
        onChanged();
      });
      _sender = null;
      // After a failure, the rest would fail too.
      if (!ok && round == _round) {
        if (_files.isNotEmpty) {
          onError('Stopped. Files not sent: ${_files.length}');
        }
        _files.clear();
      }
    }
    _sending = false;
    onChanged();
  }

  /// Stops the current file and forgets the rest.
  void cancelSend() {
    _round++;
    _files.clear();
    _sender?.cancel();
  }

  void cancelReceive() => _downloader?.cancel();

  void close() {
    _closed = true;
    cancelSend();
    cancelReceive();
    session.stop();
  }

  String _ip() => session.connection?.ip ?? session.lastIp;

  Future<void> _receive(int id) async {
    if (_closed) return;
    final downloader = _downloader = FileDownloader(
      session.info,
      ip: _ip(),
      deviceName: session.deviceName,
      currentIp: _ip,
    );
    await downloader.receive(id, DesktopSink(folder), (progress) {
      received = progress;
      onChanged();
    });
    _downloader = null;
    onChanged();
  }
}
