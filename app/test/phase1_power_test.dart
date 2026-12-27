import 'package:flutter_test/flutter_test.dart';
import 'package:open_remote_app/main.dart';

void main() {
  test('Erster Timer ohne Ersetzungshinweis', () {
    final prompt = timerPrompt('Büro', 'shutdown', 1, null);
    expect(prompt, 'Büro in 1 Minute: ${powerActionLabel("shutdown")}?');
  });

  test('Wechsel nennt alte und neue Aktion', () {
    final prompt = timerPrompt('PC', 'restart', 15, 'shutdown');
    expect(prompt, contains('15 Minuten: ${powerActionLabel("restart")}'));
    expect(prompt, contains('(${powerActionLabel("shutdown")}) wird ersetzt'));
  });

  test('protocolWarning erkennt älteren und neueren Receiver', () {
    expect(protocolWarning(protocolVersion), isNull);
    expect(protocolWarning(null), contains('Receiver aktualisieren'));
    expect(protocolWarning(1), contains('Receiver aktualisieren'));
    expect(protocolWarning(protocolVersion + 1), contains('App aktualisieren'));
  });

  test('normalizeMac und buildWolPacket erzeugen gültiges 102-Byte Magic Packet', () {
    expect(normalizeMac('aa-bb-cc-dd-ee-ff'), 'AA:BB:CC:DD:EE:FF');
    expect(normalizeMac('00:00:00:00:00:00'), isNull);
    expect(normalizeMac('FF:FF:FF:FF:FF:FF'), isNull);
    expect(normalizeMac('01:00:5E:00:00:01'), isNull); // Multicast
    expect(normalizeMac('+2:22:33:44:55:66'), isNull); // Vorzeichen ablehnen
    expect(normalizeMac('aa:bb-cc:dd:ee:ff'), isNull);

    final packet = buildWolPacket('AA:BB:CC:DD:EE:FF');
    expect(packet.length, 102);
    expect(packet.sublist(0, 6), everyElement(0xFF));
    for (var i = 0; i < 16; i++) {
      expect(
        packet.sublist(6 + i * 6, 6 + (i + 1) * 6),
        [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF],
      );
    }
  });

  test('wolBroadcastTargets ergänzt /24-Broadcast bei privater IPv4', () {
    final lan = wolBroadcastTargets('192.168.178.42:7878').map((a) => a.address).toList();
    expect(lan, ['192.168.178.255', '255.255.255.255']);

    final tailscale = wolBroadcastTargets('100.100.215.20:7878').map((a) => a.address).toList();
    expect(tailscale, ['255.255.255.255']);

    final none = wolBroadcastTargets(null).map((a) => a.address).toList();
    expect(none, ['255.255.255.255']);
  });

  test('formatCountdown formatiert Minuten und Stunden sauber', () {
    expect(formatCountdown(0), '00:00');
    expect(formatCountdown(65), '01:05');
    expect(formatCountdown(3661), '01:01:01');
  });
}
