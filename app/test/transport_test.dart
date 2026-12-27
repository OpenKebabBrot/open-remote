import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_remote_app/transport.dart';

void main() {
  test('TLS: nur der bestätigte PC darf den WebSocket öffnen', () async {
    final dir = await Directory.systemTemp.createTemp('remote-tls-');
    addTearDown(() => dir.delete(recursive: true));
    final key = '${dir.path}/key.pem';
    final cert = '${dir.path}/cert.pem';
    final result = await Process.run('openssl', [
      'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1',
      '-subj', '/CN=localhost', '-keyout', key, '-out', cert
    ]);
    expect(result.exitCode, 0);
    final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0,
        SecurityContext()..useCertificateChain(cert)..usePrivateKey(key));
    addTearDown(() => server.close(force: true));
    var upgrades = 0;
    server.listen((request) async {
      final ws = await WebSocketTransformer.upgrade(request);
      upgrades++;
      ws.add('hello');
      ws.listen((_) {});
    }, onError: (Object _) {});
    final uri = Uri.parse('wss://127.0.0.1:${server.port}/ws');
    final hash = await inspectIdentity(uri);
    expect(upgrades, 0);
    expect(hash, hasLength(64));
    final socket = await WebSocket.connect(uri.toString(), customClient: pinnedClient(uri, hash));
    expect(await socket.first, 'hello');
    await socket.close();
    await expectLater(WebSocket.connect(uri.toString(), customClient: pinnedClient(uri, '0' * 64)), throwsA(isA<HandshakeException>()));
    expect(upgrades, 1);
    expect(() => pinnedClient(uri.replace(scheme: 'ws'), hash), throwsFormatException);
  });
}
