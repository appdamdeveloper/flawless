import 'dart:convert';
import 'dart:io';

import '../security/server_certificate.dart';
import 'computer_code.dart';

/// Who this computer is to a paired phone: the token and the certificate.
/// They are saved, so that the phone returns after a restart without a scan.
/// The file is in the user's own profile; whoever reads it can pose as us.
class Identity {
  Identity(this.token, this.certificate);

  final String token;
  final ServerCertificate certificate;

  static Identity load([File? file]) {
    final saved = file ?? defaultFile();
    try {
      if (jsonDecode(saved.readAsStringSync())
          case {
            'token': final String token,
            'certificate': final String certificate,
            'key': final String key,
          }) {
        return Identity(token, ServerCertificate.fromPem(certificate, key));
      }
    } catch (_) {
      // Missing or damaged: make a new one.
    }
    final identity = Identity(newServerToken(), ServerCertificate.generate());
    try {
      saved.parent.createSync(recursive: true);
      saved.writeAsStringSync(
        jsonEncode({
          'token': identity.token,
          'certificate': identity.certificate.certificatePem,
          'key': identity.certificate.keyPem,
        }),
      );
    } on FileSystemException {
      // It works until the app is closed.
    }
    return identity;
  }

  /// The next start makes a new code; old phones must scan again.
  static bool forget([File? file]) {
    try {
      (file ?? defaultFile()).deleteSync();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  static File defaultFile() {
    final base =
        Platform.environment['APPDATA'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    final s = Platform.pathSeparator;
    return File('$base${s}Flawless${s}identity.json');
  }
}
