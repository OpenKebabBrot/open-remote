import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

class RemoteHomePage extends StatefulWidget {
  const RemoteHomePage({super.key});

  @override
  State<RemoteHomePage> createState() => _RemoteHomePageState();
}

class _RemoteHomePageState extends State<RemoteHomePage> {
  final _hostCtrl = TextEditingController(text: '100.100.215.20:7878');
  final _pinCtrl = TextEditingController();
  final _textCtrl = TextEditingController();

  WebSocketChannel? _channel;
  bool _connected = false;
  String _status = 'Nicht verbunden';
  String? _token;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _hostCtrl.text = prefs.getString('host') ?? _hostCtrl.text;
      _token = prefs.getString('token');
    });
  }

  Future<void> _connect() async {
    final host = _hostCtrl.text.trim();
    if (host.isEmpty) return;

    _disconnect();
    setState(() => _status = 'Verbinde mit $host ...');

    final uri = Uri.parse('ws://$host/ws');
    final channel = WebSocketChannel.connect(uri);
    _channel = channel;

    channel.stream.listen(
      (raw) async {
        final msg = jsonDecode(raw as String) as Map<String, dynamic>;
        if (msg['type'] == 'auth_ok') {
          final token = msg['token'] as String;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('host', host);
          await prefs.setString('token', token);
          setState(() {
            _token = token;
            _connected = true;
            _status = 'Verbunden mit ${msg['host']}';
          });
        } else if (msg['type'] == 'auth_err') {
          setState(() {
            _connected = false;
            _status = 'Auth-Fehler: ${msg['reason']}';
          });
        }
      },
      onDone: () => setState(() {
        _connected = false;
        _status = 'Verbindung getrennt';
      }),
      onError: (e) => setState(() {
        _connected = false;
        _status = 'Fehler: $e';
      }),
    );

    if (_pinCtrl.text.trim().isNotEmpty) {
      _send({'type': 'pair', 'pin': _pinCtrl.text.trim(), 'device_name': 'Mobile'});
    } else if (_token != null) {
      _send({'type': 'auth', 'token': _token});
    }
  }

  void _disconnect() {
    _channel?.sink.close();
    _channel = null;
    setState(() {
      _connected = false;
      _status = 'Nicht verbunden';
    });
  }

  void _send(Map<String, dynamic> payload) {
    _channel?.sink.add(jsonEncode(payload));
  }

  @override
  void dispose() {
    _channel?.sink.close();
    _hostCtrl.dispose();
    _pinCtrl.dispose();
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
            IconButton(
              icon: const Icon(Icons.link_off),
              onPressed: _disconnect,
              tooltip: 'Trennen',
            ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: _connected ? _buildController() : _buildConnectForm(),
      ),
    );
  }

  Widget _buildConnectForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_status, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 16),
        TextField(
          controller: _hostCtrl,
          decoration: const InputDecoration(
            labelText: 'PC-Adresse (IP:Port)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _pinCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: '6-stelliger Pairing-PIN (bei Erstverbindung)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _connect,
          icon: const Icon(Icons.cast_connected),
          label: const Text('Verbinden'),
        ),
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
