import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:shared_preferences/shared_preferences.dart';

const modifierLabels = {'ctrl': 'Strg', 'alt': 'Alt', 'shift': 'Shift', 'win': 'Win'};

/// Tasten, die schon ein Receiver mit Protokoll v2 kennt.
const _v2Codes = {
  'enter', 'backspace', 'tab', 'escape', 'space', 'up', 'down', 'left', 'right', //
  'volume_up', 'volume_down', 'volume_mute', 'media_play_pause', 'media_next', 'media_prev',
};

/// Sammelt Nachkommastellen, damit kleine Bewegungen nicht durch Runden verloren gehen.
class Accumulator {
  double _rest = 0;

  int add(double value) {
    _rest += value;
    final whole = _rest.truncate();
    _rest -= whole;
    return whole;
  }

  void reset() => _rest = 0;
}

/// Unterschied zweier Feldinhalte: so oft Backspace, dann [added] tippen.
({int backspaces, String added}) liveDiff(String before, String after) {
  final a = before.characters.toList();
  final b = after.characters.toList();
  var same = 0;
  while (same < a.length && same < b.length && a[same] == b[same]) {
    same++;
  }
  return (backspaces: a.length - same, added: b.sublist(same).join());
}

/// Alles, was die Steuer-Ansichten brauchen. Kennt keine Verbindung, nur [_send].
class Remote extends ChangeNotifier {
  Remote(this._send, {this.onUnsupported});

  final void Function(Map<String, dynamic>) _send;
  final void Function(String message)? onUnsupported;

  static const unsupported = 'Dafür braucht der PC einen neueren Receiver (Protokoll v3).';

  SharedPreferences? _prefs;
  int? serverVersion;
  bool get v3 => (serverVersion ?? 0) >= 3;

  int tab = 0;
  final Set<String> modifiers = {};
  bool dragging = false;
  Timer? _dragIdle;

  double speed = 1.8;
  bool acceleration = true;
  bool invertScroll = false;
  bool haptics = true;
  bool keepScreenOn = true;
  bool volumeKeys = true;
  bool liveTyping = true;

  final _moveX = Accumulator();
  final _moveY = Accumulator();
  final _scrollX = Accumulator();
  final _scrollY = Accumulator();

  void load(SharedPreferences prefs) {
    _prefs = prefs;
    speed = (prefs.getDouble('speed') ?? speed).clamp(0.5, 4.0);
    talkTarget = prefs.getInt('talk_target') ?? talkTarget;
    acceleration = prefs.getBool('acceleration') ?? acceleration;
    invertScroll = prefs.getBool('invert_scroll') ?? invertScroll;
    haptics = prefs.getBool('haptics') ?? haptics;
    keepScreenOn = prefs.getBool('keep_screen_on') ?? keepScreenOn;
    volumeKeys = prefs.getBool('volume_keys') ?? volumeKeys;
    liveTyping = prefs.getBool('live_typing') ?? liveTyping;
    notifyListeners();
  }

  void set({
    double? speed,
    bool? acceleration,
    bool? invertScroll,
    bool? haptics,
    bool? keepScreenOn,
    bool? volumeKeys,
    bool? liveTyping,
  }) {
    void save<T>(T? value, void Function(T) apply, Future<bool>? Function(T) store) {
      if (value == null) return;
      apply(value);
      store(value);
    }

    final p = _prefs;
    save<double>(speed, (v) => this.speed = v, (v) => p?.setDouble('speed', v));
    save<bool>(acceleration, (v) => this.acceleration = v, (v) => p?.setBool('acceleration', v));
    save<bool>(invertScroll, (v) => this.invertScroll = v, (v) => p?.setBool('invert_scroll', v));
    save<bool>(haptics, (v) => this.haptics = v, (v) => p?.setBool('haptics', v));
    save<bool>(keepScreenOn, (v) => this.keepScreenOn = v, (v) => p?.setBool('keep_screen_on', v));
    save<bool>(volumeKeys, (v) => this.volumeKeys = v, (v) => p?.setBool('volume_keys', v));
    save<bool>(liveTyping, (v) => this.liveTyping = v, (v) => p?.setBool('live_typing', v));
    notifyListeners();
  }

  void selectTab(int index) {
    endDrag();
    modifiers.clear();
    tab = index;
    notifyListeners();
  }

  void _feedback() {
    if (haptics) HapticFeedback.lightImpact();
  }

  // Tasten

  /// Sendet eine Taste. Ohne [mods] gelten die gehaltenen Tasten.
  bool key(String code, {List<String>? mods}) {
    final active = mods ?? [for (final m in modifierLabels.keys) if (modifiers.contains(m)) m];
    // Ein alter Receiver würde Modifier ignorieren und z. B. nur "c" tippen.
    if (!v3 && (active.isNotEmpty || !_v2Codes.contains(code))) {
      onUnsupported?.call(unsupported);
      return false;
    }
    _send({'type': 'key', 'code': code, if (active.isNotEmpty) 'modifiers': active});
    _feedback();
    return true;
  }

  void text(String value) {
    if (value.isNotEmpty) _send({'type': 'text', 'value': value});
  }

  void toggleModifier(String name) {
    if (!v3) {
      onUnsupported?.call(unsupported);
      return;
    }
    modifiers.contains(name) ? modifiers.remove(name) : modifiers.add(name);
    notifyListeners();
  }

  /// Überträgt eine Änderung im Live-Feld. Gibt false zurück, wenn der Feldinhalt
  /// verworfen werden soll (Zeichen wurde als Tastenkombination benutzt).
  bool type(String before, String after) {
    final diff = liveDiff(before, after);
    if (modifiers.isNotEmpty && diff.backspaces == 0 && diff.added.characters.length == 1) {
      final c = diff.added.toLowerCase();
      if (RegExp(r'^[a-z0-9]$').hasMatch(c)) {
        key(c);
      } else {
        onUnsupported?.call('Kombinationen gehen nur mit a–z, 0–9 und Sondertasten.');
      }
      return false;
    }
    for (var i = 0; i < diff.backspaces; i++) {
      _send({'type': 'key', 'code': 'backspace'});
    }
    final lines = diff.added.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (i > 0) _send({'type': 'key', 'code': 'enter'});
      text(lines[i]);
    }
    return true;
  }

  // Maus

  void move(double dx, double dy) {
    var gain = speed;
    if (acceleration) {
      final distance = Offset(dx, dy).distance;
      gain *= 1 + ((distance - 6) / 20).clamp(0.0, 1.5);
    }
    final x = _moveX.add(dx * gain);
    final y = _moveY.add(dy * gain);
    if (x == 0 && y == 0) return;
    _send({'type': 'mouse_move', 'dx': x, 'dy': y});
    if (dragging) _armDragTimeout();
  }

  /// Fingerweg in Pixeln. Standard: Inhalt folgt dem Finger.
  void scroll(double dx, double dy) {
    final factor = (invertScroll ? 1 : -1) / 24;
    final x = _scrollX.add(dx * factor);
    final y = _scrollY.add(dy * factor);
    if (x != 0 || y != 0) _send({'type': 'mouse_scroll', 'dx': x, 'dy': y});
  }

  void scrollStep(int dx, int dy) {
    final sign = invertScroll ? -1 : 1;
    _send({'type': 'mouse_scroll', 'dx': dx * sign, 'dy': dy * sign});
    _feedback();
  }

  void click(String button) {
    // Der Receiver verwirft Klicks, solange gezogen wird.
    endDrag();
    _send({'type': 'mouse_click', 'button': button});
    _feedback();
  }

  bool startDrag() {
    if (dragging) return true;
    if (!v3) {
      onUnsupported?.call(unsupported);
      return false;
    }
    dragging = true;
    _send({'type': 'mouse_down'});
    _armDragTimeout();
    _feedback();
    notifyListeners();
    return true;
  }

  void endDrag() {
    if (!dragging) return;
    _stopDrag();
    _send({'type': 'mouse_up'});
    notifyListeners();
  }

  void _stopDrag() {
    dragging = false;
    _dragIdle?.cancel();
  }

  // Der Receiver lässt nach 10 s ohne Bewegung selbst los; die Anzeige soll vorher folgen.
  void _armDragTimeout() {
    _dragIdle?.cancel();
    _dragIdle = Timer(const Duration(seconds: 9), endDrag);
  }

  /// Verbindung weg oder neu: nichts mehr senden, Haltezustände verwerfen.
  void reset() {
    _stopDrag();
    modifiers.clear();
    for (final a in [_moveX, _moveY, _scrollX, _scrollY]) {
      a.reset();
    }
    serverVersion = null;
    notifyListeners();
  }

  // Vortragstimer (läuft in der App, unabhängig von der Verbindung)

  int talkTarget = 0; // Minuten, 0 = aus
  Duration _talkBefore = Duration.zero;
  DateTime? _talkSince;
  Timer? _talkTick;
  bool _talkAlerted = false;

  bool get talkRunning => _talkSince != null;
  Duration get talkElapsed =>
      _talkBefore + (_talkSince == null ? Duration.zero : DateTime.now().difference(_talkSince!));
  bool get talkOver => talkTarget > 0 && talkElapsed >= Duration(minutes: talkTarget);

  void toggleTalk() {
    if (talkRunning) {
      _talkBefore = talkElapsed;
      _talkSince = null;
      _talkTick?.cancel();
    } else {
      _talkSince = DateTime.now();
      _talkTick = Timer.periodic(const Duration(seconds: 1), (_) => checkTalk());
    }
    notifyListeners();
  }

  void checkTalk() {
    if (talkOver && !_talkAlerted) {
      _talkAlerted = true;
      _alert();
    }
    notifyListeners();
  }

  Future<void> _alert() async {
    for (var i = 0; i < 3; i++) {
      await HapticFeedback.vibrate();
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
  }

  void resetTalk() {
    _talkTick?.cancel();
    _talkSince = null;
    _talkBefore = Duration.zero;
    _talkAlerted = false;
    notifyListeners();
  }

  void setTalkTarget(int minutes) {
    talkTarget = minutes;
    _talkAlerted = talkOver;
    _prefs?.setInt('talk_target', minutes);
    notifyListeners();
  }

  // Präsentation

  // Alte Receiver kennen Bild auf/ab nicht, die Pfeiltasten blättern genauso.
  void nextSlide() => key(v3 ? 'page_down' : 'right', mods: const []);
  void previousSlide() => key(v3 ? 'page_up' : 'left', mods: const []);

  /// Lautstärketaste des Handys.
  void volumeKey(bool up, {bool repeat = false}) {
    if (tab == 2) {
      if (!repeat) up ? nextSlide() : previousSlide();
    } else {
      key(up ? 'volume_up' : 'volume_down', mods: const []);
    }
  }

  @override
  void dispose() {
    _dragIdle?.cancel();
    _talkTick?.cancel();
    super.dispose();
  }
}
