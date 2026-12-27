import 'dart:convert';
import 'dart:io';
import 'package:open_remote_app/transport.dart';

import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_remote_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Nachgebauter Receiver auf localhost: protokolliert nur, führt nichts aus.
void main() {
  for (final version in [3, 2]) {
    testWidgets('App gegen Receiver v$version: anmelden, steuern, trennen', (tester) async {
      HttpOverrides.global = null;
      final received = <Map<String, dynamic>>[];
      final device = <Map<dynamic, dynamic>>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(deviceChannel, (call) async {
        device.add(call.arguments as Map);
        return null;
      });

      /// Echte Sockets brauchen echte Zeit: warten, bis [done] gilt.
      Future<void> settle([bool Function()? done]) async {
        for (var i = 0; i < 200; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 10));
          if (i >= 10 && (done?.call() ?? true)) return;
        }
      }

      final server = (await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('remote-fixture-');
        try {
          final key = '${dir.path}/key.pem';
          final cert = '${dir.path}/cert.pem';
          final result = await Process.run('openssl', ['req', '-x509', '-newkey',
            'rsa:2048', '-nodes', '-days', '1', '-subj', '/CN=localhost',
            '-keyout', key, '-out', cert]);
          expect(result.exitCode, 0);
          return await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0,
            SecurityContext()..useCertificateChain(cert)..usePrivateKey(key));
        } finally {
          await dir.delete(recursive: true);
        }
      }))!;
      await tester.runAsync(() async {
        server.listen((request) async {
          final socket = await WebSocketTransformer.upgrade(request);
          socket.add(jsonEncode({'type': 'hello', 'version': version, 'nonce': 'ab'}));
          socket.listen((raw) {
            final msg = jsonDecode(raw as String) as Map<String, dynamic>;
            received.add(msg);
            if (msg['type'] == 'auth') socket.add(jsonEncode({'type': 'auth_ok', 'host': 'testpc'}));
          });
        });
      });

      final address = '127.0.0.1:${server.port}';
      final hash = (await tester.runAsync(() => inspectIdentity(Uri.parse('wss://$address/ws'))))!;
      SharedPreferences.setMockInitialValues(
          {'last_name': 'testpc', 'last_address': address, 'tls:testpc': hash, 'token4:$hash': 'geheim'});
      await tester.runAsync(() async {
        await tester.pumpWidget(const OpenRemoteApp());
      });
      await settle(() => find.text('Verbunden mit testpc').evaluate().isNotEmpty);

      expect(find.text('Verbunden mit testpc'), findsOneWidget);
      expect(find.byTooltip('Power & Timer'), findsOneWidget);
      expect(device.last, {'keepScreenOn': true, 'captureVolume': true});
      expect(received.single['proof'], authProof('geheim', 'ab'));
      received.clear();

      // Lautstärketaste des Handys kommt als PC-Lautstärke an.
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        deviceChannel.name,
        const StandardMethodCodec()
            .encodeMethodCall(const MethodCall('volumeKey', {'up': true, 'repeat': false})),
        (_) {},
      );
      await tester.tap(find.text('Ziehen'));
      await tester.pump();
      await tester.tap(find.byTooltip('Trennen'));
      await settle();

      expect(
        received.map((m) => m['type']),
        version == 3 ? ['key', 'mouse_down', 'mouse_up'] : ['key'],
      );
      if (version == 2) expect(find.textContaining('Receiver aktualisieren'), findsNothing);
      expect(device.last, {'keepScreenOn': false, 'captureVolume': false});

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));
      await tester.runAsync(() => server.close(force: true));
    });
  }
}
