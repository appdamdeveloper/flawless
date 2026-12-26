import 'dart:convert';
import 'dart:math';

/// The content of the pairing QR code.
class PairingInfo {
  const PairingInfo({
    required this.ips,
    required this.port,
    required this.token,
    required this.fingerprint,
  });

  final List<String> ips;
  final int port;
  final String token;

  /// SHA-256 of the desktop certificate, as hex.
  final String fingerprint;

  String encode() => jsonEncode({
    'v': 1,
    'ips': ips,
    'port': port,
    'fp': fingerprint,
    'token': token,
  });

  /// Returns null if [text] is not a Flawless pairing code.
  static PairingInfo? decode(String text) {
    try {
      if (jsonDecode(text)
          case {
            'v': 1,
            'ips': final List<dynamic> ips,
            'port': final int port,
            'fp': final String fingerprint,
            'token': final String token,
          }
          when port > 0 &&
              port < 65536 &&
              fingerprint.length == 64 &&
              ips.every((ip) => ip is String)) {
        return PairingInfo(
          ips: ips.cast<String>(),
          port: port,
          token: token,
          fingerprint: fingerprint,
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

String newToken() {
  final random = Random.secure();
  final bytes = List<int>.generate(12, (_) => random.nextInt(256));
  return base64Url.encode(bytes);
}
