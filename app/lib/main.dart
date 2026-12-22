import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:nsd/nsd.dart' as nsd;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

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

String authProof(String token, String nonce) =>
    Hmac(sha256, utf8.encode(token)).convert(utf8.encode(nonce)).toString();

String authError(String? reason) => switch (reason) {
      'invalid_pin' => 'Falsche PIN. Tippe den PC an und versuche es erneut.',
      'invalid_token' => 'Kopplung ungültig. Tippe den PC an und gib die PIN neu ein.',
      'locked' => 'Zu viele falsche PINs. Warte eine Minute.',
      _ => 'Anmeldung abgelehnt: $reason',
    };

class RemoteHomePage extends StatefulWidget {
  const RemoteHomePage({super.key});

  @override
  State<RemoteHomePage> createState() => _RemoteHomePageState();
}

class _RemoteHomePageState extends State<RemoteHomePage> with WidgetsBindingObserver {
  final _textCtrl = TextEditingController();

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
  String _status = '';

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
    if (pin != null) await _connect(pc, pin: pin);
  }

  Future<void> _manual() async {
    final input = await _ask('IP-Adresse eingeben', 'z. B. 192.168.1.20');
    if (input == null) return;
    final address = input.contains(':') ? input : '$input:7878';
    // Ohne Suche ist die Adresse der Name des PCs.
    await _select(Pc(address, address, ''));
  }

  Future<String?> _ask(String title, String hint, {bool number = false}) async {
    var value = '';
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          autofocus: true,
          keyboardType: number ? TextInputType.number : TextInputType.url,
          decoration: InputDecoration(helperText: hint),
          onChanged: (v) => value = v,
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(context, value), child: const Text('OK')),
        ],
      ),
    );
    final trimmed = result?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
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
    setState(() {
      _current = pc;
      _connected = false;
      _status = 'Verbinde mit ${pc.name} …';
    });

    void fail(String status) {
      // Ereignisse alter Verbindungen ignorieren.
      if (!mounted || _channel != channel) return;
      _channel = null;
      _authTimeout?.cancel();
      channel.sink.close();
      setState(() {
        _connected = false;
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
        if (msg['type'] == 'hello') {
          final token = _tokenFor(pc);
          if (pin != null) {
            _send({'type': 'pair', 'pin': pin, 'device_name': 'Mobile'});
          } else if (token != null) {
            _send({'type': 'auth', 'proof': authProof(token, msg['nonce'] as String)});
          }
        } else if (msg['type'] == 'auth_ok') {
          _authTimeout?.cancel();
          setState(() {
            _connected = true;
            _status = 'Verbunden mit ${msg['host']}';
          });
          final token = msg['token'] as String?;
          if (token != null) await _prefs!.setString('token:${pc.name}', token);
          await _prefs!.setString('last_name', pc.name);
          await _prefs!.setString('last_address', pc.address);
        } else if (msg['type'] == 'auth_err') {
          if (msg['reason'] == 'invalid_token') await _prefs!.remove('token:${pc.name}');
          fail(authError(msg['reason'] as String?));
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
    _channel?.sink.close();
    _channel = null;
    setState(() {
      _connected = false;
      _status = '';
    });
  }

  void _send(Map<String, dynamic> payload) {
    _channel?.sink.add(jsonEncode(payload));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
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
        if (_current != null && !_pcs.any((p) => p.name == _current!.name))
          ListTile(
            leading: const Icon(Icons.history),
            title: Text(_current!.name),
            subtitle: const Text('Zuletzt versucht – erneut verbinden'),
            onTap: () => _select(_current!),
          ),
        TextButton(onPressed: _manual, child: const Text('IP-Adresse manuell eingeben')),
      ],
    );
  }

  Widget _buildController() {
    return Column(
      children: [
        Text(_status, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        // Quick-Actions (Lautstärke, Media, Lock)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            IconButton.filledTonal(
              onPressed: () => _send({'type': 'key', 'code': 'volume_down'}),
              icon: const Icon(Icons.volume_down),
            ),
            IconButton.filledTonal(
              onPressed: () => _send({'type': 'key', 'code': 'volume_mute'}),
              icon: const Icon(Icons.volume_off),
            ),
            IconButton.filledTonal(
              onPressed: () => _send({'type': 'key', 'code': 'volume_up'}),
              icon: const Icon(Icons.volume_up),
            ),
            IconButton.filledTonal(
              onPressed: () => _send({'type': 'key', 'code': 'media_play_pause'}),
              icon: const Icon(Icons.play_arrow),
            ),
            IconButton.filledTonal(
              onPressed: () => _send({'type': 'action', 'name': 'lock_screen'}),
              icon: const Icon(Icons.lock),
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
