import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../security/fingerprint.dart';
import '../security/server_certificate.dart';
import 'pairing.dart';

/// The number that both computers must agree on. It depends on the certificate
/// that each side sees, so a computer in the middle gives another number.
String pairNumber(String fingerprint, String a, String b) {
  final bytes = sha256.convert(utf8.encode('$fingerprint|$a|$b')).bytes;
  final value = bytes.take(4).fold(0, (v, byte) => v * 256 + byte);
  return (value % 1000000).toString().padLeft(6, '0');
}

String _hash(String text) => sha256.convert(utf8.encode(text)).toString();

class _Lines {
  _Lines(this.socket)
    : _lines = StreamIterator(
        socket
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter()),
      );

  final SecureSocket socket;
  final StreamIterator<String> _lines;

  Future<Map<String, dynamic>> next(Duration wait) async {
    if (!await _lines.moveNext().timeout(wait)) {
      throw const SocketException('closed');
    }
    final value = jsonDecode(_lines.current);
    if (value is! Map<String, dynamic>) throw const FormatException('bad');
    return value;
  }

  void send(Map<String, Object> message) =>
      socket.add(utf8.encode('${jsonEncode(message)}\n'));
}

/// Answers the computers that ask to pair with this one.
class PairHost {
  PairHost({
    required this.certificate,
    required this.token,
    required this.serverPort,
    required this.ask,
  });

  final ServerCertificate certificate;
  final String token;
  final int serverPort;

  /// Shows [number]. [typed] completes with true when the other side typed it.
  /// Returns true if the user here allows the computer.
  final Future<bool> Function(String name, String number, Future<bool> typed)
  ask;

  SecureServerSocket? _server;
  bool _busy = false;

  Future<int> start() async {
    final server = await SecureServerSocket.bind(
      InternetAddress.anyIPv4,
      0,
      certificate.context(),
    );
    _server = server;
    server.listen(_handle, onError: (Object _) {});
    return server.port;
  }

  Future<void> stop() async => _server?.close();

  Future<void> _handle(SecureSocket socket) async {
    socket.done.then((_) {}, onError: (Object _) {});
    // One request at a time, so that dialogs cannot pile up.
    if (_busy) return socket.destroy();
    _busy = true;
    try {
      final lines = _Lines(socket);
      const short = Duration(seconds: 10);
      final hello = await lines.next(short);
      final mine = newToken();
      lines.send({'nonce': mine});
      final theirs = (await lines.next(short))['nonce'] as String;
      // Chosen before ours was known, so the number cannot be searched for.
      if (_hash(theirs) != hello['commit']) return;
      final name = '${hello['name']}';
      final typed = lines
          .next(const Duration(minutes: 1))
          .then((m) => m['ok'] == true, onError: (Object _) => false);
      final allowed = await ask(
        name.length > 40 ? name.substring(0, 40) : name,
        pairNumber(certificate.fingerprint, theirs, mine),
        typed,
      );
      if (allowed && await typed) {
        lines.send({'token': token, 'port': serverPort});
        await socket.flush();
      }
    } catch (_) {
      // A broken request: nothing was given.
    } finally {
      socket.destroy();
      _busy = false;
    }
  }
}

/// The asking side.
class PairRequest {
  PairRequest._(this._lines, this._fingerprint, this._number);

  final _Lines _lines;
  final String _fingerprint;
  final String _number;

  static Future<PairRequest> start(
    String address,
    int port, {
    required String name,
  }) async {
    final socket = await SecureSocket.connect(
      address,
      port,
      timeout: const Duration(seconds: 5),
      // Self-signed: the number is what proves who it is.
      onBadCertificate: (_) => true,
    );
    socket.done.then((_) {}, onError: (Object _) {});
    try {
      final fingerprint = certificateFingerprint(socket.peerCertificate!.der);
      final lines = _Lines(socket);
      final mine = newToken();
      lines.send({'name': name, 'commit': _hash(mine)});
      final reply = await lines.next(const Duration(seconds: 10));
      final theirs = reply['nonce'] as String;
      lines.send({'nonce': mine});
      return PairRequest._(
        lines,
        fingerprint,
        pairNumber(fingerprint, mine, theirs),
      );
    } catch (_) {
      socket.destroy();
      rethrow;
    }
  }

  /// Returns null if [typed] is wrong or the other side said no.
  Future<PairingInfo?> confirm(String typed) async {
    try {
      if (typed.trim() != _number) return null;
      _lines.send({'ok': true});
      final reply = await _lines.next(const Duration(minutes: 1));
      return PairingInfo(
        ips: [_lines.socket.remoteAddress.address],
        port: reply['port'] as int,
        token: reply['token'] as String,
        fingerprint: _fingerprint,
      );
    } catch (_) {
      return null;
    } finally {
      cancel();
    }
  }

  void cancel() => _lines.socket.destroy();
}
