import 'dart:convert';
import 'dart:math';

/// The content of the pairing QR code.
class PairingInfo {
  const PairingInfo({
    required this.ips,
    required this.port,
    required this.token,
    this.fingerprint = '', // filled when TLS is added (step 7)
  });

  final List<String> ips;
  final int port;
  final String token;
  final String fingerprint;

  String encode() => jsonEncode(
        {'v': 1, 'ips': ips, 'port': port, 'fp': fingerprint, 'token': token},
      );
}

String newToken() {
  final random = Random.secure();
  final bytes = List<int>.generate(12, (_) => random.nextInt(256));
  return base64Url.encode(bytes);
}
