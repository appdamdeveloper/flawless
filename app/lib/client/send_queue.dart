import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../files/file_source.dart';
import '../files/received.dart';
import '../files/transfer_progress.dart';
import 'connection_session.dart';
import 'file_sender.dart';

/// The files that go from the phone to the computer, one after another.
/// The buttons and Android's Share both use it, with or without a screen.
class SendQueue extends ChangeNotifier {
  SendQueue(this._session) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'added') await _takeShared();
      if (call.method == 'cancel') cancel();
    });
    _takeShared();
  }

  static const _channel = MethodChannel('flawless/share');

  final ConnectionSession? Function() _session;
  final _files = <PickedInfo>[];
  FileSender? _sender;
  TransferProgress? progress;
  bool sending = false;
  int total = 0;
  int sent = 0;

  /// Changes on every cancel.
  int _round = 0;
  String _shown = '';

  /// Files that did not start yet.
  int get waiting => _files.length;

  Future<void> _takeShared() async {
    try {
      final uris = await _channel.invokeListMethod<String>('take');
      add([for (final uri in uris ?? const <String>[]) PickedInfo(uri)]);
    } on MissingPluginException {
      // Not on Android.
    }
  }

  void add(List<PickedInfo> files) {
    if (files.isEmpty) return;
    if (!sending && _files.isEmpty) {
      total = 0;
      sent = 0;
      progress = null;
    }
    total += files.length;
    _files.addAll(files);
    notifyListeners();
    if (!sending && _session()?.state != LinkState.connected) {
      _notice('Waiting for the computer', body: 'Files: ${_files.length}');
    }
    pump();
  }

  void cancel() {
    _round++;
    _files.clear();
    total = 0;
    sent = 0;
    progress = null;
    _sender?.cancel();
    _notice(null);
    notifyListeners();
  }

  /// Starts sending when there is a computer. Called again when it connects.
  Future<void> pump() async {
    if (sending || _files.isEmpty) return;
    if (_session()?.state != LinkState.connected) return;
    sending = true;
    notifyListeners();
    final round = _round;
    var failed = false;
    while (_files.isNotEmpty && !failed && round == _round) {
      final session = _session();
      if (session == null) break;
      try {
        failed = !await _send(session, _files.removeAt(0), round);
      } on PlatformException {
        failed = true;
      }
    }
    sending = false;
    if (round == _round) {
      if (failed) _files.clear();
      _notice(failed ? 'Failed' : 'Done', body: '$sent of $total sent');
    }
    notifyListeners();
    // Files that were added after a cancel.
    if (round != _round) pump();
  }

  Future<bool> _send(
    ConnectionSession session,
    PickedInfo chosen,
    int round,
  ) async {
    final file = await PickedFile.open(chosen);
    if (round != _round || file.size < 0) {
      await file.close();
      return false;
    }
    final sender = _sender = FileSender(
      session.info,
      ip: session.connection?.ip ?? session.lastIp,
      deviceName: session.deviceName,
      currentIp: () => session.connection?.ip ?? session.lastIp,
    );
    var ok = false;
    var name = '';
    await sender.send(file, (next) {
      ok = next.done;
      name = next.name;
      if (round != _round) return;
      progress = next;
      if (next.done) sent++;
      final percent = (next.fraction * 100).floor();
      final title = 'Sending ${sent + (next.done ? 0 : 1)} of $total';
      // Android drops notifications that change too often.
      if (_shown != '$title $percent') {
        _shown = '$title $percent';
        _notice(title, body: next.name, percent: percent);
      }
      notifyListeners();
    });
    _sender = null;
    if (ok) Received.history.add(name, null, true);
    return ok;
  }

  /// The progress notification; a null title removes it.
  void _notice(String? title, {String body = '', int? percent}) {
    _channel.invokeMethod<void>('notice', {
      'title': title,
      'body': body,
      'percent': percent,
    }).catchError((Object _) {});
  }
}
