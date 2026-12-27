import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:nsd/nsd.dart' as nsd;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

const int protocolVersion = 2;
final _hexByteRe = RegExp(r'^[0-9a-fA-F]{2}$');

void main() {
  runApp(const OpenRemoteApp());
}

class OpenRemoteApp extends StatelessWidget {
  const OpenRemoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'open-remote',
      theme: ThemeData.dark(useMaterial3: true),
      home: const RemoteHomePage(),
    );
  }
}

class Pc {
  const Pc(this.name, this.address, this.os);
  final String name;
  final String address;
  final String os;
}

String timerPrompt(String pc, String action, int minutes, String? previous) {
  final unit = minutes == 1 ? 'Minute' : 'Minuten';
  final plan = '$pc in $minutes $unit: ${powerActionLabel(action)}?';
  if (previous == null) return plan;
  return '$plan\n\nDer laufende Timer (${powerActionLabel(previous)}) wird ersetzt.';
}

class _ActivePowerTimer {
  const _ActivePowerTimer(this.action, this.endsAt);
  final String action;
  final DateTime endsAt;

  int get remainingSeconds {
    final ms = endsAt.difference(DateTime.now()).inMilliseconds;
    if (ms <= 0) return 0;
    return (ms + 999) ~/ 1000;
  }
}

String authProof(String token, String nonce) =>
    Hmac(sha256, utf8.encode(token)).convert(utf8.encode(nonce)).toString();

String authError(String? reason) => switch (reason) {
      'invalid_pin' => 'Falsche PIN. Tippe den PC an und versuche es erneut.',
      'invalid_token' => 'Kopplung ungültig. Tippe den PC an und gib die PIN neu ein.',
      'locked' => 'Zu viele falsche PINs. Warte eine Minute.',
      _ => 'Anmeldung abgelehnt: $reason',
    };

String? protocolWarning(int? serverVersion) {
  if (serverVersion == null || serverVersion < protocolVersion) {
    return 'Receiver ist veraltet – bitte Receiver aktualisieren (Power-Funktionen ggf. nicht verfügbar).';
  }
  if (serverVersion > protocolVersion) {
    return 'App ist veraltet – bitte open-remote App aktualisieren.';
  }
  return null;
}

String powerActionLabel(String action) => switch (action) {
      'shutdown' => 'Herunterfahren',
      'restart' => 'Neustart',
      'sleep' => 'Energie sparen',
      'hibernate' => 'Ruhezustand',
      'logoff' => 'Abmelden',
      'lock_screen' => 'Sperren',
      _ => action,
    };

String formatCountdown(int totalSeconds) {
  final s = totalSeconds < 0 ? 0 : totalSeconds;
  final hours = s ~/ 3600;
  final minutes = (s % 3600) ~/ 60;
  final secs = s % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = secs.toString().padLeft(2, '0');
  return hours > 0 ? '${hours.toString().padLeft(2, '0')}:$mm:$ss' : '$mm:$ss';
}

List<int> parseMacBytes(String raw) {
  final trimmed = raw.trim();
  final sep = trimmed.contains(':')
      ? ':'
      : trimmed.contains('-')
          ? '-'
          : null;
  if (sep == null) throw const FormatException('Ungültige MAC-Adresse');
  final parts = trimmed.split(sep);
  if (parts.length != 6) throw const FormatException('Ungültige MAC-Adresse');
  final bytes = <int>[];
  for (final p in parts) {
    if (!_hexByteRe.hasMatch(p)) throw const FormatException('Ungültige MAC-Adresse');
    bytes.add(int.parse(p, radix: 16));
  }
  final allZero = bytes.every((b) => b == 0);
  final allFF = bytes.every((b) => b == 0xFF);
  if (allZero || allFF || (bytes[0] & 1) != 0) {
    throw const FormatException('Ungültige Unicast-MAC-Adresse');
  }
  return bytes;
}

String? normalizeMac(String raw) {
  try {
    final bytes = parseMacBytes(raw);
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(':');
  } on FormatException {
    return null;
  }
}

Uint8List buildWolPacket(String mac) {
  final macBytes = parseMacBytes(mac);
  final packet = Uint8List(6 + 16 * 6);
  for (var i = 0; i < 6; i++) {
    packet[i] = 0xFF;
  }
  for (var i = 0; i < 16; i++) {
    packet.setRange(6 + i * 6, 6 + (i + 1) * 6, macBytes);
  }
  return packet;
}

bool _isPrivateIpv4(InternetAddress ip) {
  if (ip.type != InternetAddressType.IPv4) return false;
  final b = ip.rawAddress;
  return b[0] == 10 ||
      (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
      (b[0] == 192 && b[1] == 168);
}

List<InternetAddress> wolBroadcastTargets(String? lastAddress) {
  final targets = <InternetAddress>[];
  if (lastAddress != null && lastAddress.isNotEmpty) {
    final host = lastAddress.split(':').first.trim();
    final ip = InternetAddress.tryParse(host);
    if (ip != null && _isPrivateIpv4(ip)) {
      final b = ip.rawAddress;
      targets.add(InternetAddress('${b[0]}.${b[1]}.${b[2]}.255'));
    }
  }
  final global = InternetAddress('255.255.255.255');
  if (!targets.any((t) => t.address == global.address)) {
    targets.add(global);
  }
  return targets;
}

Future<List<InternetAddress>> _resolveWolTargets(String? lastAddress) async {
  final targets = wolBroadcastTargets(lastAddress);
  // Falls lastAddress nicht privat war (z. B. Tailscale), zusätzlich lokale LAN-/24-Broadcasts prüfen.
  if (targets.length == 1) {
    try {
      final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          if (_isPrivateIpv4(addr)) {
            final b = addr.rawAddress;
            final directed = InternetAddress('${b[0]}.${b[1]}.${b[2]}.255');
            if (!targets.any((t) => t.address == directed.address)) {
              targets.insert(0, directed);
            }
          }
        }
      }
    } catch (_) {
      // Fallback bleibt 255.255.255.255.
    }
  }
  return targets;
}

Future<void> sendWolPacket(String mac, {String? lastAddress}) async {
  final packet = buildWolPacket(mac);
  final targets = await _resolveWolTargets(lastAddress);
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  var sent = 0;
  Object? lastErr;
  try {
    socket.broadcastEnabled = true;
    for (var attempt = 0; attempt < 3; attempt++) {
      for (final target in targets) {
        try {
          if (socket.send(packet, target, 9) > 0) sent++;
        } catch (e) {
          lastErr = e;
        }
      }
      if (attempt < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  } finally {
    socket.close();
  }
  if (sent == 0) {
    throw SocketException('Magic Packet konnte nicht gesendet werden${lastErr != null ? ' ($lastErr)' : ''}');
  }
}

class _AskDialog extends StatefulWidget {
  const _AskDialog({
    required this.title,
    required this.hint,
    required this.number,
    required this.initialValue,
    this.validator,
  });

  final String title;
  final String hint;
  final bool number;
  final String initialValue;
  final String? Function(String)? validator;

  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  late final TextEditingController _ctrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _ctrl.text.trim();
    if (trimmed.isEmpty) {
      Navigator.pop(context);
      return;
    }
    final err = widget.validator?.call(trimmed);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    Navigator.pop(context, trimmed);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: widget.number ? TextInputType.number : TextInputType.url,
        decoration: InputDecoration(helperText: widget.hint, errorText: _error),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(onPressed: _submit, child: const Text('OK')),
      ],
    );
  }
}

class RemoteHomePage extends StatefulWidget {
  const RemoteHomePage({super.key});

  @override
  State<RemoteHomePage> createState() => _RemoteHomePageState();
}

class _RemoteHomePageState extends State<RemoteHomePage> with WidgetsBindingObserver {
  final _textCtrl = TextEditingController();
  final _timerNotifier = ValueNotifier<_ActivePowerTimer?>(null);

  nsd.Discovery? _discovery;
  List<Pc> _pcs = [];
  SharedPreferences? _prefs;
  WebSocketChannel? _channel;
  Pc? _current;
  bool _connected = false;
  bool _autoConnect = true;
  bool _searching = false;
  Timer? _retry;
  Timer? _authTimeout;
  Timer? _timerTick;
  String _status = '';
  String? _versionWarning;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _prefs = prefs);
    _retry = Timer.periodic(const Duration(seconds: 10), (_) => _reconnect());
    _reconnect();
    await _search();
  }

  Future<void> _search() async {
    if (_searching) return;
    _searching = true;
    try {
      final old = _discovery;
      _discovery = null;
      if (old != null) await nsd.stopDiscovery(old);
      final d = await nsd.startDiscovery('_openremote._tcp', ipLookupType: nsd.IpLookupType.v4);
      if (!mounted) {
        await nsd.stopDiscovery(d);
        return;
      }
      _discovery = d;
      d.addListener(_onServices);
      _onServices();
    } catch (e) {
      if (mounted) setState(() => _status = 'PC-Suche nicht möglich: $e');
    } finally {
      _searching = false;
    }
  }

  void _onServices() {
    final pcs = [
      for (final s in _discovery?.services ?? <nsd.Service>[])
        if (s.name != null && s.port != null)
          for (final a in (s.addresses ?? []).where((a) => a.type == InternetAddressType.IPv4).take(1))
            Pc(s.name!, '${a.address}:${s.port}', _txt(s, 'os')),
    ];
    if (!mounted) return;
    setState(() => _pcs = pcs);
    // Zuletzt genutzter PC hat vielleicht eine neue IP bekommen.
    final last = _prefs?.getString('last_name');
    for (final pc in pcs) {
      if (_autoConnect && _channel == null && pc.name == last && _tokenFor(pc) != null) {
        _connect(pc);
      }
    }
  }

  String _txt(nsd.Service s, String key) {
    final v = s.txt?[key];
    return v == null ? '' : utf8.decode(v, allowMalformed: true);
  }

  String? _tokenFor(Pc pc) => _prefs?.getString('token:${pc.name}');
  String? _macFor(String name) => _prefs?.getString('mac:$name');

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _clearTimer() {
    _timerTick?.cancel();
    _timerTick = null;
    _timerNotifier.value = null;
  }

  void _refreshTimerDisplay() {
    final active = _timerNotifier.value;
    if (active == null) return;
    if (active.remainingSeconds <= 0) {
      _clearTimer();
    } else {
      // Neue Instanz triggert ValueListenableBuilder im Banner und im offenen BottomSheet.
      _timerNotifier.value = _ActivePowerTimer(active.action, active.endsAt);
    }
  }

  void _applyTimerState(Map<String, dynamic> msg) {
    _timerTick?.cancel();
    _timerTick = null;
    final active = msg['active'] == true;
    final action = msg['action'] as String?;
    final rem = (msg['remaining_seconds'] as num?)?.toInt() ?? 0;
    if (!active || action == null || rem <= 0) {
      _timerNotifier.value = null;
      return;
    }
    _timerNotifier.value = _ActivePowerTimer(
      action,
      DateTime.now().add(Duration(seconds: rem)),
    );
    _timerTick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      _refreshTimerDisplay();
    });
  }

  void _reconnect() {
    final name = _prefs?.getString('last_name');
    final address = _prefs?.getString('last_address');
    if (!_autoConnect || _channel != null || name == null || address == null) return;
    final pc = Pc(name, address, '');
    if (_tokenFor(pc) != null) _connect(pc);
  }

  Future<void> _select(Pc pc) async {
    _autoConnect = true;
    if (_tokenFor(pc) != null) return _connect(pc);
    final pin = await _ask('PIN für ${pc.name}', 'Die 6 Ziffern aus dem Receiver-Fenster', number: true);
    if (pin != null && mounted) await _connect(pc, pin: pin);
  }

  Future<void> _manual() async {
    final input = await _ask('IP-Adresse eingeben', 'z. B. 192.168.1.20');
    if (input == null || !mounted) return;
    final address = input.contains(':') ? input : '$input:7878';
    // Ohne Suche ist die Adresse der Name des PCs.
    await _select(Pc(address, address, ''));
  }

  Future<String?> _ask(
    String title,
    String hint, {
    bool number = false,
    String initialValue = '',
    String? Function(String)? validator,
  }) async {
    if (!mounted) return null;
    return showDialog<String>(
      context: context,
      builder: (_) => _AskDialog(
        title: title,
        hint: hint,
        number: number,
        initialValue: initialValue,
        validator: validator,
      ),
    );
  }

  Future<bool> _confirm(
    String title,
    String body, {
    String confirmLabel = 'Ausführen',
    bool destructive = false,
  }) async {
    if (!mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error)
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _connect(Pc pc, {String? pin}) async {
    _channel?.sink.close();
    final WebSocketChannel channel;
    try {
      channel = IOWebSocketChannel.connect(
        Uri.parse('ws://${pc.address}/ws'),
        pingInterval: const Duration(seconds: 5),
      );
    } on FormatException {
      setState(() => _status = 'Ungültige Adresse: ${pc.address}');
      return;
    }
    _channel = channel;
    _clearTimer();
    setState(() {
      _current = pc;
      _connected = false;
      _versionWarning = null;
      _status = 'Verbinde mit ${pc.name} …';
    });

    void fail(String status) {
      // Ereignisse alter Verbindungen ignorieren.
      if (!mounted || _channel != channel) return;
      _channel = null;
      _authTimeout?.cancel();
      _clearTimer();
      channel.sink.close();
      setState(() {
        _connected = false;
        _versionWarning = null;
        _status = status;
      });
      // Alte Adresse tot, die Suche kennt aber schon die neue.
      for (final p in _pcs) {
        if (_autoConnect && pin == null && p.name == pc.name && p.address != pc.address && _tokenFor(p) != null) {
          _connect(p);
          break;
        }
      }
    }

    final unreachable = '${pc.name} ist nicht erreichbar. Läuft der Receiver und ist das Handy im selben Netz?';
    channel.stream.listen(
      (raw) async {
        if (!mounted || _channel != channel) return;
        final Map<String, dynamic> msg;
        try {
          msg = jsonDecode(raw as String) as Map<String, dynamic>;
        } catch (_) {
          fail(unreachable);
          return;
        }
        final type = msg['type'];
        if (type == 'hello') {
          final nonce = msg['nonce'] as String?;
          if (nonce == null || nonce.isEmpty) {
            fail('Receiver ist zu alt – bitte Receiver aktualisieren.');
            return;
          }
          final serverVer = msg['version'] is int ? msg['version'] as int : null;
          setState(() => _versionWarning = protocolWarning(serverVer));
          final token = _tokenFor(pc);
          if (pin != null) {
            _send({'type': 'pair', 'pin': pin, 'device_name': 'Mobile'});
          } else if (token != null) {
            _send({'type': 'auth', 'proof': authProof(token, nonce)});
          }
        } else if (type == 'auth_ok') {
          _authTimeout?.cancel();
          setState(() {
            _connected = true;
            _status = 'Verbunden mit ${msg['host']}';
          });
          final prefs = _prefs;
          final token = msg['token'] as String?;
          if (token != null) await prefs?.setString('token:${pc.name}', token);
          final rawMac = msg['mac'] as String?;
          if (rawMac != null && prefs?.getBool('mac_manual:${pc.name}') != true) {
            final normMac = normalizeMac(rawMac);
            if (normMac != null) await prefs?.setString('mac:${pc.name}', normMac);
          }
          await prefs?.setString('last_name', pc.name);
          await prefs?.setString('last_address', pc.address);
        } else if (type == 'auth_err') {
          if (msg['reason'] == 'invalid_token') await _prefs?.remove('token:${pc.name}');
          fail(authError(msg['reason'] as String?));
        } else if (type == 'power_timer_state') {
          _applyTimerState(msg);
        } else if (type == 'action_ok') {
          final label = powerActionLabel(msg['name'] as String? ?? '');
          _snack('Ausgeführt: $label');
        } else if (type == 'action_err') {
          final label = powerActionLabel(msg['name'] as String? ?? '');
          final reason = msg['reason'] as String? ?? 'unbekannt';
          _snack('Fehler ($label): $reason');
        }
      },
      onDone: () => fail(_connected ? 'Verbindung getrennt' : unreachable),
      onError: (_) => fail(unreachable),
    );

    // Ohne Antwort (hängender oder veralteter Receiver) nicht ewig warten.
    _authTimeout?.cancel();
    _authTimeout = Timer(const Duration(seconds: 6), () => fail(unreachable));
    try {
      await channel.ready;
    } catch (_) {
      fail(unreachable);
    }
  }

  void _disconnect() {
    _autoConnect = false;
    _authTimeout?.cancel();
    _clearTimer();
    _channel?.sink.close();
    _channel = null;
    setState(() {
      _connected = false;
      _versionWarning = null;
      _status = '';
    });
  }

  void _send(Map<String, dynamic> payload) {
    _channel?.sink.add(jsonEncode(payload));
  }

  Future<void> _runPowerAction(String action, {bool destructive = false}) async {
    final ch = _channel;
    if (!_connected || ch == null) return;
    final label = powerActionLabel(action);
    final pcName = _current?.name ?? 'PC';
    final ok = await _confirm(
      '$label?',
      '$pcName wirklich jetzt ausführen: $label?',
      confirmLabel: label,
      destructive: destructive,
    );
    if (!ok || !mounted || !_connected || _channel != ch) return;
    _send({'type': 'action', 'name': action});
  }

  Future<void> _schedulePowerTimer(String action, int minutes) async {
    final ch = _channel;
    if (!_connected || ch == null) return;
    final previous = _timerNotifier.value?.action;
    final verb = previous == null ? 'Timer starten' : 'Timer ersetzen';
    final ok = await _confirm(
      '$verb?',
      timerPrompt(_current?.name ?? 'PC', action, minutes, previous),
      confirmLabel: verb,
      destructive: action == 'shutdown' || action == 'restart',
    );
    if (!ok || !mounted || !_connected || _channel != ch) return;
    _send({'type': 'power_timer', 'action': action, 'seconds': minutes * 60});
  }

  Future<void> _openPowerSheet() async {
    var timerAction = 'shutdown';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          Future<void> pickCustomMinutes() async {
            final raw = await _ask(
              'Timer in Minuten',
              'Zwischen 1 und 1440 Minuten (24 Std.)',
              number: true,
              validator: (v) {
                final m = int.tryParse(v);
                return (m == null || m < 1 || m > 1440)
                    ? 'Bitte eine Zahl zwischen 1 und 1440 eingeben.'
                    : null;
              },
            );
            if (raw == null || !mounted) return;
            final mins = int.parse(raw);
            if (sheetCtx.mounted) Navigator.pop(sheetCtx);
            await _schedulePowerTimer(timerAction, mins);
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Power', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.error,
                        ),
                        icon: const Icon(Icons.power_settings_new),
                        label: const Text('Herunterfahren'),
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          _runPowerAction('shutdown', destructive: true);
                        },
                      ),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.restart_alt),
                        label: const Text('Neustart'),
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          _runPowerAction('restart', destructive: true);
                        },
                      ),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.bedtime),
                        label: const Text('Energie sparen'),
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          _runPowerAction('sleep');
                        },
                      ),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.nights_stay),
                        label: const Text('Ruhezustand'),
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          _runPowerAction('hibernate');
                        },
                      ),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.logout),
                        label: const Text('Abmelden'),
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          _runPowerAction('logoff', destructive: true);
                        },
                      ),
                    ],
                  ),
                  const Divider(height: 28),
                  Text('Timer (läuft auf dem PC)', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  ValueListenableBuilder<_ActivePowerTimer?>(
                    valueListenable: _timerNotifier,
                    builder: (_, active, __) {
                      if (active == null || active.remainingSeconds <= 0) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Card(
                          child: ListTile(
                            leading: const Icon(Icons.timer),
                            title: Text(
                              '${powerActionLabel(active.action)} in ${formatCountdown(active.remainingSeconds)}',
                            ),
                            trailing: TextButton(
                              onPressed: () {
                                Navigator.pop(sheetCtx);
                                _send({'type': 'power_timer_cancel'});
                              },
                              child: const Text('Abbrechen'),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final a in const ['shutdown', 'restart', 'sleep', 'hibernate', 'logoff'])
                        ChoiceChip(
                          label: Text(powerActionLabel(a)),
                          selected: timerAction == a,
                          onSelected: (_) => setSheetState(() => timerAction = a),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final mins in const [15, 30, 60])
                        OutlinedButton(
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            _schedulePowerTimer(timerAction, mins);
                          },
                          child: Text('$mins Min'),
                        ),
                      OutlinedButton(
                        onPressed: pickCustomMinutes,
                        child: const Text('Eigene …'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<String?> _editMac(String name) async {
    final current = _macFor(name) ?? '';
    final input = await _ask(
      'MAC-Adresse für $name',
      'z. B. AA:BB:CC:DD:EE:FF (für Wake-on-LAN)',
      initialValue: current,
      validator: (v) => normalizeMac(v) == null
          ? 'Ungültige MAC-Adresse (Format AA:BB:CC:DD:EE:FF).'
          : null,
    );
    if (input == null || !mounted) return null;
    final normalized = normalizeMac(input)!;
    await _prefs?.setString('mac:$name', normalized);
    await _prefs?.setBool('mac_manual:$name', true);
    if (mounted) setState(() {});
    _snack('MAC-Adresse gespeichert: $normalized');
    return normalized;
  }

  Future<void> _wakePc(String name, String? address) async {
    var mac = _macFor(name);
    if (mac == null) {
      mac = await _editMac(name);
      if (mac == null || !mounted) return;
    }
    final ok = await _confirm(
      'PC einschalten?',
      '$name ($mac) per Wake-on-LAN einschalten?',
      confirmLabel: 'Einschalten',
    );
    if (!ok || !mounted) return;
    try {
      await sendWolPacket(mac, lastAddress: address);
      _snack('Wake-on-LAN an $mac gesendet. (Benötigt WoL im BIOS/Adapter, meist LAN-Kabel.)');
    } catch (e) {
      _snack('Wake-on-LAN fehlgeschlagen: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshTimerDisplay();
      _reconnect();
      _search();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final d = _discovery;
    if (d != null) nsd.stopDiscovery(d).ignore();
    _retry?.cancel();
    _authTimeout?.cancel();
    _timerTick?.cancel();
    _timerNotifier.dispose();
    _channel?.sink.close();
    _channel = null;
    _textCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('open-remote'),
        actions: [
          if (_connected)
            IconButton(icon: const Icon(Icons.link_off), onPressed: _disconnect, tooltip: 'Trennen')
          else
            IconButton(icon: const Icon(Icons.refresh), onPressed: _search, tooltip: 'Neu suchen'),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: _connected ? _buildController() : _buildPcList(),
      ),
    );
  }

  Widget _buildPcList() {
    final savedName = _current?.name ?? _prefs?.getString('last_name');
    final savedAddress = _current?.address ?? _prefs?.getString('last_address');
    final showSavedOffline = savedName != null &&
        savedAddress != null &&
        !_pcs.any((p) => p.name == savedName);
    final savedMac = savedName != null ? _macFor(savedName) : null;

    return ListView(
      children: [
        if (_status.isNotEmpty)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_status)),
        if (_pcs.isEmpty)
          const ListTile(
            leading: Icon(Icons.search),
            title: Text('Suche PCs in deinem Netz …'),
            subtitle: Text('Receiver am PC starten, Handy ins selbe WLAN.'),
          ),
        for (final pc in _pcs)
          Card(
            child: ListTile(
              leading: const Icon(Icons.computer),
              title: Text(pc.name),
              subtitle: Text([pc.os, pc.address].where((s) => s.isNotEmpty).join(' · ')),
              onTap: () => _select(pc),
            ),
          ),
        if (showSavedOffline)
          Card(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.history),
                    title: Text(savedName),
                    subtitle: Text(
                      savedMac != null
                          ? 'Offline · $savedAddress\nMAC: $savedMac'
                          : 'Offline · $savedAddress · Tippen zum Verbinden',
                    ),
                    onTap: () => _select(Pc(savedName, savedAddress, '')),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () => _wakePc(savedName, savedAddress),
                          icon: const Icon(Icons.power_settings_new),
                          label: const Text('Einschalten (WoL)'),
                        ),
                        const SizedBox(width: 8),
                        TextButton.icon(
                          onPressed: () => _editMac(savedName),
                          icon: const Icon(Icons.edit, size: 18),
                          label: Text(savedMac != null ? 'MAC ändern' : 'MAC eintragen'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        TextButton(onPressed: _manual, child: const Text('IP-Adresse manuell eingeben')),
      ],
    );
  }

  Widget _buildController() {
    return Column(
      children: [
        Text(_status, style: Theme.of(context).textTheme.labelLarge),
        if (_versionWarning != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.amber.withValues(alpha: 0.6)),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: Colors.amber, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _versionWarning!,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ValueListenableBuilder<_ActivePowerTimer?>(
          valueListenable: _timerNotifier,
          builder: (_, active, __) {
            if (active == null || active.remainingSeconds <= 0) {
              return const SizedBox.shrink();
            }
            return Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(Icons.timer, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${powerActionLabel(active.action)} in ${formatCountdown(active.remainingSeconds)}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: () => _send({'type': 'power_timer_cancel'}),
                    child: const Text('Abbrechen'),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        // Quick-Actions (Lautstärke, Media, Lock, Power)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            IconButton.filledTonal(
              onPressed: () => _send({'type': 'key', 'code': 'volume_down'}),
              icon: const Icon(Icons.volume_down),
              tooltip: 'Leiser',
            ),
            IconButton.filledTonal(
              onPressed: () => _send({'type': 'key', 'code': 'volume_mute'}),
              icon: const Icon(Icons.volume_off),
              tooltip: 'Stumm',
            ),
            IconButton.filledTonal(
              onPressed: () => _send({'type': 'key', 'code': 'volume_up'}),
              icon: const Icon(Icons.volume_up),
              tooltip: 'Lauter',
            ),
            IconButton.filledTonal(
              onPressed: () => _send({'type': 'key', 'code': 'media_play_pause'}),
              icon: const Icon(Icons.play_arrow),
              tooltip: 'Play/Pause',
            ),
            IconButton.filledTonal(
              onPressed: () => _runPowerAction('lock_screen'),
              icon: const Icon(Icons.lock),
              tooltip: 'Sperren',
            ),
            IconButton.filledTonal(
              onPressed: _openPowerSheet,
              icon: const Icon(Icons.power_settings_new),
              tooltip: 'Power & Timer',
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Touchpad
        Expanded(
          child: GestureDetector(
            onPanUpdate: (d) {
              _send({
                'type': 'mouse_move',
                'dx': (d.delta.dx * 1.8).round(),
                'dy': (d.delta.dy * 1.8).round(),
              });
            },
            onTap: () => _send({'type': 'mouse_click', 'button': 'left'}),
            onDoubleTap: () => _send({'type': 'mouse_click', 'button': 'double_left'}),
            onLongPress: () => _send({'type': 'mouse_click', 'button': 'right'}),
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white10,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white24),
              ),
              alignment: Alignment.center,
              child: const Text(
                'Touchpad\n(Tippen = Links · Halten = Rechts)',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white54),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Maus-Tasten
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _send({'type': 'mouse_click', 'button': 'left'}),
                child: const Text('Links'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () => _send({'type': 'mouse_click', 'button': 'right'}),
                child: const Text('Rechts'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Tastatur-Eingabe
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _textCtrl,
                decoration: const InputDecoration(
                  hintText: 'Text an PC senden ...',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (val) {
                  if (val.isNotEmpty) {
                    _send({'type': 'text', 'value': val});
                    _textCtrl.clear();
                  }
                  _send({'type': 'key', 'code': 'enter'});
                },
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: () {
                if (_textCtrl.text.isNotEmpty) {
                  _send({'type': 'text', 'value': _textCtrl.text});
                  _textCtrl.clear();
                }
              },
              icon: const Icon(Icons.send),
            ),
            IconButton(
              onPressed: () => _send({'type': 'key', 'code': 'backspace'}),
              icon: const Icon(Icons.backspace_outlined),
            ),
          ],
        ),
      ],
    );
  }
}
