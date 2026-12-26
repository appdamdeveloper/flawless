import 'dart:io';
import 'dart:math';

import '../security/fingerprint.dart';
import 'desktop_server.dart';
import 'pairing.dart';

const _tokenLength = 10;

/// The token of the server. It can be typed, unlike a long random string.
String newServerToken() {
  final random = Random.secure();
  return [
    for (var i = 0; i < _tokenLength; i++)
      codeAlphabet[random.nextInt(codeAlphabet.length)],
  ].join();
}

/// What the user types on the other computer: who to trust, then the token.
String computerCode(String token, String fingerprint) {
  final code = '${shortFingerprint(fingerprint)}$token';
  return [
    for (var i = 0; i < code.length; i += 5)
      code.substring(i, min(i + 5, code.length)),
  ].join('-');
}

/// Returns null if the address ("IP" or "IP:port") or the code is not valid.
PairingInfo? computerPairing(String address, String code) {
  final parts = address.trim().split(':');
  final port = parts.length == 2
      ? int.tryParse(parts[1])
      : DesktopServer.defaultPort;
  final ip = InternetAddress.tryParse(parts.first);
  if (parts.length > 2 ||
      port == null ||
      port <= 0 ||
      port > 65535 ||
      ip == null ||
      ip.type != InternetAddressType.IPv4) {
    return null;
  }
  // Forgives small typing differences.
  final clean = code
      .toUpperCase()
      .replaceAll(RegExp(r'[\s-]'), '')
      .replaceAll('O', '0')
      .replaceAll(RegExp('[IL]'), '1');
  if (clean.length != shortFingerprintLength + _tokenLength ||
      !clean.split('').every(codeAlphabet.contains)) {
    return null;
  }
  return PairingInfo(
    ips: [parts.first],
    port: port,
    fingerprint: clean.substring(0, shortFingerprintLength),
    token: clean.substring(shortFingerprintLength),
  );
}
