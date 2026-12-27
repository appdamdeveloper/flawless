import 'dart:convert';
import 'dart:io';

import 'package:basic_utils/basic_utils.dart';

import 'fingerprint.dart';

/// A self-signed certificate, kept between runs (see identity.dart).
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

  /// Loads a saved one. Throws if it is damaged.
  factory ServerCertificate.fromPem(String certificate, String key) {
    final loaded = ServerCertificate._(
      certificate,
      key,
      certificateFingerprint(CryptoUtils.getBytesFromPEMString(certificate)),
    );
    loaded.context();
    return loaded;
  }

  final String _certificatePem;
  final String _keyPem;

  String get certificatePem => _certificatePem;
  String get keyPem => _keyPem;

  /// SHA-256 of the certificate, as hex.
  final String fingerprint;

  SecurityContext context() => SecurityContext()
    ..useCertificateChainBytes(utf8.encode(_certificatePem))
    ..usePrivateKeyBytes(utf8.encode(_keyPem));
}
