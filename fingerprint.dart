import 'package:crypto/crypto.dart';

/// SHA-256 of a certificate in DER form, as hex.
String certificateFingerprint(List<int> der) => sha256.convert(der).toString();
