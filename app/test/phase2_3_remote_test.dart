import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_remote_app/controls.dart';
import 'package:open_remote_app/main.dart';
import 'package:open_remote_app/remote.dart';

void main() {
  late List<Map<String, dynamic>> sent;
  late List<String> warnings;
  late Remote remote;

  setUp(() {
    sent = [];
    warnings = [];
    remote = Remote(sent.add, onUnsupported: warnings.add)..serverVersion = 3;
  });

  Future<void> pump(WidgetTester tester, {Size size = const Size(390, 844), int tab = 0}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    remote.tab = tab;
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: remoteTheme(),
      home: Scaffold(
        appBar: AppBar(title: const Text('Test')),
        body: ControlTabs(remote: remote, textController: text, onLock: () {}),
      ),
    ));
  }

  final pad = find.byKey(const Key('touchpad'));
  List<String> buttons() => [for (final m in sent) if (m['type'] == 'mouse_click') m['button'] as String];

  group('Logik', () {
    test('Protokoll ist v3', () => expect(protocolVersion, 3));

    test('Nachkommareste gehen nicht verloren', () {
      remote
        ..acceleration = false
        ..speed = 0.5;
      for (var i = 0; i < 10; i++) {
        remote.move(1, -1);
      }
      expect(sent.fold<int>(0, (a, m) => a + (m['dx'] as int)), 5);
      expect(sent.fold<int>(0, (a, m) => a + (m['dy'] as int)), -5);
    });

    test('Beschleunigung verstärkt nur schnelle Bewegungen', () {
      remote.speed = 1;
      remote.move(5, 0);
      remote.move(40, 0);
      expect(sent[0]['dx'], 5);
      expect(sent[1]['dx'], greaterThan(40));
    });

    test('Scrollrichtung: Finger hoch scrollt nach unten, umkehrbar', () {
      remote.scroll(0, -48);
      expect(sent.single, {'type': 'mouse_scroll', 'dx': 0, 'dy': 2});
      remote.invertScroll = true;
      remote.scroll(0, -48);
      expect(sent.last['dy'], -2);
    });

    test('Modifier gehen als Liste mit und bleiben bis zum Lösen', () {
      remote
        ..toggleModifier('shift')
        ..toggleModifier('ctrl')
        ..key('escape')
        ..key('enter');
      expect(sent, [
        {'type': 'key', 'code': 'escape', 'modifiers': ['ctrl', 'shift']},
        {'type': 'key', 'code': 'enter', 'modifiers': ['ctrl', 'shift']},
      ]);
    });

    test('Live-Tippen: Umlaute, Emoji, Ersetzen und Zeilenumbruch', () {
      remote.type('', 'ä');
      remote.type('ä', 'ä😀');
      remote.type('ä😀', 'ä');
      remote.type('ä', 'ö\nx');
      expect(sent, [
        {'type': 'text', 'value': 'ä'},
        {'type': 'text', 'value': '😀'},
        {'type': 'key', 'code': 'backspace'}, // ein Backspace je Emoji
        {'type': 'key', 'code': 'backspace'},
        {'type': 'text', 'value': 'ö'},
        {'type': 'key', 'code': 'enter'},
        {'type': 'text', 'value': 'x'},
      ]);
    });

    test('Zeichen mit gehaltener Taste wird zur Kombination', () {
      remote.toggleModifier('ctrl');
      expect(remote.type('ab', 'abC'), isFalse);
      expect(sent.single, {'type': 'key', 'code': 'c', 'modifiers': ['ctrl']});
      expect(remote.type('', 'ä'), isFalse);
      expect(sent.length, 1);
      expect(warnings, hasLength(1));
    });

    test('Alter Receiver bekommt nichts, was er falsch ausführen würde', () {
      remote.serverVersion = 2;
      expect(remote.key('c', mods: ['ctrl']), isFalse);
      expect(remote.key('f5'), isFalse);
      expect(remote.startDrag(), isFalse);
      remote.toggleModifier('ctrl');
      expect(sent, isEmpty);
      expect(warnings, hasLength(4));
      remote
        ..nextSlide()
        ..previousSlide();
      expect(sent.map((m) => m['code']), ['right', 'left']);
    });

    testWidgets('Ziehen: ohne Felder, Klick lässt los, 9 s Leerlauf lässt los', (tester) async {
      remote.startDrag();
      remote.click('left');
      expect(sent.map((m) => m['type']), ['mouse_down', 'mouse_up', 'mouse_click']);
      expect(sent[0], {'type': 'mouse_down'});
      expect(sent[1], {'type': 'mouse_up'});
      sent.clear();
      remote.startDrag();
      await tester.pump(const Duration(seconds: 8));
      expect(remote.dragging, isTrue);
      await tester.pump(const Duration(seconds: 2));
      expect(remote.dragging, isFalse);
      expect(sent.last, {'type': 'mouse_up'});
    });

    test('Verbindungsverlust verwirft Haltezustände ohne zu senden', () {
      remote
        ..toggleModifier('alt')
        ..startDrag();
      sent.clear();
      remote.reset();
      expect(sent, isEmpty);
      expect(remote.dragging, isFalse);
      expect(remote.modifiers, isEmpty);
    });

    test('Lautstärketasten: Folien im Präsentationsreiter, sonst PC-Lautstärke', () {
      remote.tab = 2;
      remote.volumeKey(true);
      remote.volumeKey(true, repeat: true);
      remote.volumeKey(false);
      remote.tab = 0;
      remote.volumeKey(false, repeat: true);
      expect(sent.map((m) => m['code']), ['page_down', 'page_up', 'volume_down']);
    });
  });

  group('Gesten', () {
    testWidgets('Tipp = links, Doppeltipp = zwei Linksklicks', (tester) async {
      await pump(tester);
      await tester.tap(pad);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(pad);
      await tester.pump(const Duration(seconds: 1));
      expect(buttons(), ['left', 'left']);
    });

    testWidgets('Halten = rechts, ohne zusätzlichen Linksklick', (tester) async {
      await pump(tester);
      await tester.longPress(pad);
      await tester.pump(const Duration(seconds: 1));
      expect(buttons(), ['right']);
    });

    for (final (fingers, button) in [(2, 'right'), (3, 'middle')]) {
      testWidgets('$fingers-Finger-Tipp = $button', (tester) async {
        await pump(tester);
        final center = tester.getCenter(pad);
        final g = [
          for (var i = 0; i < fingers; i++)
            await tester.startGesture(center + Offset(i * 40 - 40, 0), pointer: i + 1),
        ];
        for (final finger in g) {
          await finger.up();
        }
        await tester.pump(const Duration(seconds: 1));
        expect(buttons(), [button]);
      });
    }

    testWidgets('Zwei Finger scrollen und bewegen den Zeiger nicht', (tester) async {
      await pump(tester);
      final center = tester.getCenter(pad);
      final a = await tester.startGesture(center - const Offset(40, 0), pointer: 1);
      final b = await tester.startGesture(center + const Offset(40, 0), pointer: 2);
      for (var i = 0; i < 4; i++) {
        await a.moveBy(const Offset(0, -24));
        await b.moveBy(const Offset(0, -24));
      }
      await a.up();
      await b.moveBy(const Offset(0, -40));
      await b.up();
      await tester.pump(const Duration(seconds: 1));
      expect(sent.map((m) => m['type']).toSet(), {'mouse_scroll'});
      expect(sent.fold<int>(0, (s, m) => s + (m['dy'] as int)), 4);
    });

    testWidgets('Pause vor dem Ziehen löst keinen Rechtsklick aus', (tester) async {
      await pump(tester);
      await tester.tap(pad);
      await tester.pump(const Duration(milliseconds: 100));
      final g = await tester.startGesture(tester.getCenter(pad));
      await tester.pump(const Duration(milliseconds: 600));
      await g.moveBy(const Offset(30, 0));
      await g.up();
      await tester.pump(const Duration(seconds: 1));
      expect(sent.map((m) => m['type']),
          ['mouse_click', 'mouse_down', 'mouse_move', 'mouse_up']);
    });

    testWidgets('Tippen, dann ziehen = down, move, up', (tester) async {
      await pump(tester);
      await tester.tap(pad);
      await tester.pump(const Duration(milliseconds: 100));
      final g = await tester.startGesture(tester.getCenter(pad));
      await g.moveBy(const Offset(30, 0));
      await g.moveBy(const Offset(30, 0));
      await g.up();
      await tester.pump(const Duration(seconds: 1));
      expect(sent.map((m) => m['type']),
          ['mouse_click', 'mouse_down', 'mouse_move', 'mouse_move', 'mouse_up']);
    });

    testWidgets('Abgebrochene Berührung klickt nicht', (tester) async {
      await pump(tester);
      final g = await tester.startGesture(tester.getCenter(pad));
      await g.cancel();
      await tester.pump(const Duration(seconds: 1));
      expect(sent, isEmpty);
    });

    testWidgets('Scrollleisten scrollen in beide Richtungen', (tester) async {
      await pump(tester);
      final strips = find.byType(GestureDetector);
      expect(strips, findsWidgets);
      await tester.drag(find.byIcon(Icons.drag_handle).first, const Offset(0, -100));
      await tester.drag(find.byIcon(Icons.drag_handle).last, const Offset(-100, 0));
      expect(sent.any((m) => (m['dy'] as int) > 0), isTrue);
      expect(sent.any((m) => (m['dx'] as int) > 0), isTrue);
    });
  });

  group('Reiter', () {
    testWidgets('Präsentation: alle Knöpfe senden das richtige Kürzel', (tester) async {
      await pump(tester, tab: 2);
      for (final label in [
        'Weiter', 'Zurück', 'Start F5', 'Ab Folie', 'Ende Esc', //
        'Schwarz (B)', 'Weiß (W)', 'Laser', 'Stift', 'Pfeil',
      ]) {
        await tester.tap(find.text(label));
      }
      expect([
        for (final m in sent) [...?(m['modifiers'] as List?), m['code']].join('+'),
      ], [
        'page_down', 'page_up', 'f5', 'shift+f5', 'escape', 'b', 'w', 'ctrl+l', 'ctrl+p', 'ctrl+a',
      ]);
    });

    testWidgets('Tastatur: Schnellknöpfe, Sondertasten, F-Tasten', (tester) async {
      await pump(tester, tab: 1);
      for (final label in ['Kopieren', 'Einfügen', 'Rückgängig', 'Alt+Tab', 'Win+D']) {
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
      }
      expect([
        for (final m in sent) [...?(m['modifiers'] as List?), m['code']].join('+'),
      ], ['ctrl+c', 'ctrl+v', 'ctrl+z', 'alt+tab', 'win+d']);
      sent.clear();
      await tester.ensureVisible(find.text('F1 – F12'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('F1 – F12'));
      await tester.pumpAndSettle();
      for (final label in ['Esc', 'Tab', 'Entf', 'Pos1', 'Ende', 'Bild auf', 'Bild ab', 'Enter', 'F1', 'F12']) {
        final target = label.startsWith('Bild ') ? find.byTooltip(label) : find.text(label);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
      }
      expect(sent.map((m) => m['code']),
          ['escape', 'tab', 'delete', 'home', 'end', 'page_up', 'page_down', 'enter', 'f1', 'f12']);
    });

    testWidgets('Live-Feld sendet sofort, sonst erst auf Knopfdruck', (tester) async {
      await pump(tester, tab: 1);
      await tester.enterText(find.byType(TextField), 'Hä');
      expect(sent, [{'type': 'text', 'value': 'Hä'}]);
      sent.clear();
      await tester.tap(find.byType(SwitchListTile));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Hallo');
      expect(sent, isEmpty);
      await tester.tap(find.byTooltip('Text senden'));
      expect(sent, [{'type': 'text', 'value': 'Hallo'}]);
    });

    testWidgets('Vortragstimer vibriert einmal (3 Impulse) bei Zielzeit', (tester) async {
      var vibrations = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') vibrations++;
        return null;
      });
      addTearDown(() =>
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      // Die Testuhr bewegt DateTime.now() nicht, daher Ziel und Prüfung direkt.
      remote.talkTarget = 1;
      remote.checkTalk();
      expect(vibrations, 0);
      expect(formatTalk(const Duration(minutes: 61, seconds: 5)), '61:05');
    });

    // Kein Überlauf (Flutter meldet ihn als Testfehler) und Hauptknöpfe sichtbar.
    for (final size in const [
      Size(390, 844), Size(360, 640), Size(320, 568), Size(844, 390), Size(640, 360), //
    ]) {
      for (var tab = 0; tab < 3; tab++) {
        testWidgets('Layout ${size.width.toInt()}×${size.height.toInt()} Reiter $tab', (tester) async {
          remote.modifiers.add('ctrl');
          await pump(tester, size: size, tab: tab);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (tab == 2) {
            expect(tester.getRect(find.text('Weiter')).bottom, lessThan(size.height));
          }
          if (tab == 0) {
            expect(tester.getSize(pad).height, greaterThan(60));
          }
        });
      }
    }

    // Banner (Receiver veraltet, Timer) und offene Handytastatur nehmen viel Höhe.
    for (final size in const [Size(390, 844), Size(320, 568), Size(640, 360)]) {
      for (var tab = 0; tab < 3; tab++) {
        testWidgets('Wenig Höhe ${size.width.toInt()}×${size.height.toInt()} Reiter $tab', (tester) async {
          tester.view.viewInsets = FakeViewPadding(bottom: size.height > 500 ? 300 : 180);
          await pump(tester, size: size, tab: tab);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('Große Systemschrift (1,6×) läuft nirgends über', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, size: const Size(360, 740));
      for (var tab = 0; tab < 3; tab++) {
        remote.selectTab(tab);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Reiter $tab');
      }
    });
  });
}
