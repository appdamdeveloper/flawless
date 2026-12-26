import 'dart:convert';
import 'dart:io';

import 'package:basic_utils/basic_utils.dart';

import 'fingerprint.dart';

/// A self-signed certificate that lives as long as the app is open.
/// The phone trusts it only because its fingerprint is in the QR code.
class ServerCertificate {
  ServerCertificate._(this._certificatePem, this._keyPem, this.fingerprint);

  factory ServerCertificate.generate() {
    final pair = CryptoUtils.generateEcKeyPair();
    final privateKey = pair.privateKey as ECPrivateKey;
    final csr = X509Utils.generateEccCsrPem(
      {'CN': 'Flawless'},
      privateKey,
      pair.publicKey as ECPublicKey,
    );
    final certificate = X509Utils.generateSelfSignedCertificate(
      privateKey,
      csr,
      3650,
      // A computer with a slightly fast clock must not matter.
      notBefore: DateTime.now().subtract(const Duration(days: 1)),
    );
    return ServerCertificate._(
      certificate,
      CryptoUtils.encodeEcPrivateKeyToPem(privateKey),
      certificateFingerprint(CryptoUtils.getBytesFromPEMString(certificate)),
    );
  }

  final String _certificatePem;
  final String _keyPem;

  /// SHA-256 of the certificate, as hex.
  final String fingerprint;

  SecurityContext context() => SecurityContext()
    ..useCertificateChainBytes(utf8.encode(_certificatePem))
    ..usePrivateKeyBytes(utf8.encode(_keyPem));
}
