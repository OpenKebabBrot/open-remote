import 'dart:io';
import 'package:crypto/crypto.dart';

String fingerprint(X509Certificate certificate) =>
    sha256.convert(certificate.der).toString();

/// Probe only. No WebSocket upgrade, PIN or other application data.
Future<String> inspectIdentity(Uri uri) async {
  final socket = await SecureSocket.connect(uri.host, uri.port,
      context: SecurityContext(withTrustedRoots: false),
      onBadCertificate: (_) => true,
      timeout: const Duration(seconds: 5));
  try {
    return fingerprint(socket.peerCertificate!);
  } finally {
    socket.destroy();
  }
}

HttpClient pinnedClient(Uri uri, String expected) {
  if (uri.scheme != 'wss' || !RegExp(r'^[0-9a-f]{64}$').hasMatch(expected)) {
    throw const FormatException('Ungültige TLS-Identität');
  }
  return HttpClient(context: SecurityContext(withTrustedRoots: false))
    ..findProxy = ((_) => 'DIRECT')
    ..connectionTimeout = const Duration(seconds: 5)
    ..badCertificateCallback = (cert, host, port) =>
        host == uri.host && port == uri.port && fingerprint(cert) == expected;
}
