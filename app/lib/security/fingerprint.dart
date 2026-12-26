import 'package:crypto/crypto.dart';

/// SHA-256 of a certificate in DER form, as hex.
String certificateFingerprint(List<int> der) => sha256.convert(der).toString();

/// Letters and digits that are not confused with each other (no I, L, O, U).
const codeAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

const shortFingerprintLength = 10;

/// The first 50 bits of [hex], short enough to type on another computer.
String shortFingerprint(String hex) {
  var bits = int.parse(hex.substring(0, 13), radix: 16) >> 2;
  var text = '';
  for (var i = 0; i < shortFingerprintLength; i++) {
    text = codeAlphabet[bits & 31] + text;
    bits >>= 5;
  }
  return text;
}
