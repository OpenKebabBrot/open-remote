import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import 'remote.dart';
import 'touchpad.dart';

const _gap = SizedBox(height: 8, width: 8);

class MouseTab extends StatelessWidget {
  const MouseTab({super.key, required this.remote, required this.onLock});

  final Remote remote;
  final VoidCallback onLock;

  Widget _media(IconData icon, String tooltip, VoidCallback onPressed) =>
      IconButton.filledTonal(icon: Icon(icon), tooltip: tooltip, onPressed: onPressed);

  @override
  Widget build(BuildContext context) {
    final quick = Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 8,
      runSpacing: 4,
      children: [
        _media(Icons.volume_down, 'Leiser', () => remote.key('volume_down', mods: const [])),
        _media(Icons.volume_off, 'Stumm', () => remote.key('volume_mute', mods: const [])),
        _media(Icons.volume_up, 'Lauter', () => remote.key('volume_up', mods: const [])),
        _media(Icons.play_arrow, 'Play/Pause', () => remote.key('media_play_pause', mods: const [])),
        _media(Icons.lock_outline, 'Sperren', onLock),
      ],
    );
    final pad = Column(
      children: [
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: Touchpad(
                  remote: remote,
                  label: 'Tippen: links · Halten: rechts\n'
                      '2 Finger: scrollen, Tipp = rechts\n'
                      '3-Finger-Tipp: Mitte\n'
                      'Tippen, dann ziehen: Drag & Drop',
                ),
              ),
              _gap,
              ScrollStrip(remote: remote, axis: Axis.vertical),
            ],
          ),
        ),
        _gap,
        Padding(
          padding: const EdgeInsets.only(right: 52),
          child: ScrollStrip(remote: remote, axis: Axis.horizontal),
        ),
      ],
    );
    Widget button(String label, String value) => Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
            onPressed: () => remote.click(value),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
          ),
        );
    final buttons = Row(
      children: [
        button('Links', 'left'),
        _gap,
        button('Mitte', 'middle'),
        _gap,
        button('Rechts', 'right'),
      ],
    );
    final drag = ListenableBuilder(
      listenable: remote,
      builder: (context, _) => SizedBox(
        width: double.infinity,
        child: remote.dragging
            ? FilledButton.icon(
                onPressed: remote.endDrag,
                icon: const Icon(Icons.pan_tool),
                label: const Text('Loslassen'),
              )
            : OutlinedButton.icon(
                onPressed: remote.startDrag,
                icon: const Icon(Icons.pan_tool_outlined),
                label: const Text('Ziehen'),
              ),
      ),
    );

    Widget layout(bool wide) => wide
        ? Row(
            children: [
              Expanded(child: pad),
              _gap,
              SizedBox(
                width: 272,
                child: SingleChildScrollView(
                  child: Column(children: [quick, _gap, buttons, _gap, drag]),
                ),
              ),
            ],
          )
        : Column(children: [quick, _gap, Expanded(child: pad), _gap, buttons, _gap, drag]);

    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth > box.maxHeight && box.maxWidth >= 480;
        final needed = wide ? 200.0 : 400.0;
        if (box.maxHeight >= needed) return layout(wide);
        return SingleChildScrollView(child: SizedBox(height: needed, child: layout(wide)));
      },
    );
  }
}

/// Raster mit gleich breiten Tasten.
class _Keys extends StatelessWidget {
  const _Keys(this.columns, this.children);

  final int columns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final width = ((box.maxWidth - (columns - 1) * 8) / columns).floorToDouble();
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final c in children) SizedBox(width: width, child: c)],
          );
        },
      );
}

class KeyboardTab extends StatefulWidget {
  const KeyboardTab({super.key, required this.remote, required this.controller});

  final Remote remote;
  final TextEditingController controller;

  @override
  State<KeyboardTab> createState() => _KeyboardTabState();
}

class _KeyboardTabState extends State<KeyboardTab> {
  String _sent = '';
  final _focus = FocusNode();

  Remote get _remote => widget.remote;
  TextEditingController get _ctrl => widget.controller;

  @override
  void initState() {
    super.initState();
    _sent = widget.controller.text;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _changed(String value) {
    if (!_remote.liveTyping) return;
    if (_remote.type(_sent, value)) {
      _sent = value;
    } else {
      _ctrl.value = TextEditingValue(
        text: _sent,
        selection: TextSelection.collapsed(offset: _sent.length),
      );
    }
  }

  void _clear() {
    _ctrl.clear();
    _sent = '';
  }

  void _sendText() {
    _remote.text(_ctrl.text);
    _clear();
  }

  void _submit() {
    if (!_remote.liveTyping) _remote.text(_ctrl.text);
    _remote.key('enter');
    _clear();
    _focus.requestFocus();
  }

  Widget _key(String label, String code, {String? tooltip, IconData? icon, IconData? trailing}) {
    final button = OutlinedButton(
      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
      onPressed: () {
        // Die Markierung im Feld gilt nach fremden Tasten nicht mehr.
        if (_remote.key(code)) _clear();
      },
      child: icon != null
          ? Icon(icon, semanticLabel: tooltip)
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [Text(label, maxLines: 1), if (trailing != null) Icon(trailing, size: 18)],
              ),
            ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }

  Widget _arrow(IconData icon, String code, String tooltip) => IconButton.outlined(
        icon: Icon(icon),
        tooltip: tooltip,
        onPressed: () {
          if (_remote.key(code)) _clear();
        },
      );

  Widget _shortcut(String label, String code, List<String> mods) => FilledButton.tonal(
        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
        onPressed: () => _remote.key(code, mods: mods),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _remote,
      builder: (context, _) => SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _ctrl,
              focusNode: _focus,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.send,
              onChanged: _changed,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: _remote.liveTyping ? 'Live tippen' : 'Text an PC senden',
                border: const OutlineInputBorder(),
                suffixIcon: _remote.liveTyping
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.send),
                        tooltip: 'Text senden',
                        onPressed: _sendText,
                      ),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Jede Eingabe sofort senden'),
              value: _remote.liveTyping,
              onChanged: (v) {
                _clear();
                _remote.set(liveTyping: v);
              },
            ),
            _Keys(4, [
              for (final m in modifierLabels.entries)
                FilterChip(
                  label: SizedBox(width: double.infinity, child: Text(m.value, textAlign: TextAlign.center)),
                  labelPadding: EdgeInsets.zero,
                  showCheckmark: false,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  selected: _remote.modifiers.contains(m.key),
                  onSelected: (_) => _remote.toggleModifier(m.key),
                ),
            ]),
            if (_remote.modifiers.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Gehalten: ${_remote.modifiers.map((m) => modifierLabels[m]).join(' + ')} – '
                  'erneut antippen zum Lösen.',
                  style: TextStyle(color: Theme.of(context).colorScheme.primary),
                ),
              ),
            _gap,
            _Keys(4, [
              _key('Esc', 'escape'),
              _key('Tab', 'tab'),
              _key('Entf', 'delete'),
              _key('', 'backspace', icon: Icons.backspace_outlined, tooltip: 'Rücktaste'),
              _key('Pos1', 'home'),
              _key('Ende', 'end'),
              _key('Bild', 'page_up', trailing: Icons.arrow_upward, tooltip: 'Bild auf'),
              _key('Bild', 'page_down', trailing: Icons.arrow_downward, tooltip: 'Bild ab'),
            ]),
            _gap,
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _arrow(Icons.arrow_back, 'left', 'Pfeil links'),
                _arrow(Icons.arrow_upward, 'up', 'Pfeil hoch'),
                _arrow(Icons.arrow_downward, 'down', 'Pfeil runter'),
                _arrow(Icons.arrow_forward, 'right', 'Pfeil rechts'),
                const SizedBox(width: 4),
                Expanded(child: _key('Enter', 'enter')),
              ],
            ),
            const SizedBox(height: 16),
            _Keys(3, [
              _shortcut('Kopieren', 'c', const ['ctrl']),
              _shortcut('Einfügen', 'v', const ['ctrl']),
              _shortcut('Rückgängig', 'z', const ['ctrl']),
              _shortcut('Alt+Tab', 'tab', const ['alt']),
              _shortcut('Win+D', 'd', const ['win']),
            ]),
            _gap,
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('F1 – F12'),
              children: [
                _Keys(4, [for (var i = 1; i <= 12; i++) _key('F$i', 'f$i')]),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String formatTalk(Duration d) {
  final s = d.inSeconds;
  final mm = (s ~/ 60).toString().padLeft(2, '0');
  return '$mm:${(s % 60).toString().padLeft(2, '0')}';
}

class PresentationTab extends StatelessWidget {
  const PresentationTab({super.key, required this.remote});

  final Remote remote;

  Widget _button(String label, VoidCallback onPressed) => OutlinedButton(
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
        onPressed: onPressed,
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      );

  Widget _talk(BuildContext context) {
    final theme = Theme.of(context);
    final over = remote.talkOver;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            liveRegion: over,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  if (over) ...[Icon(Icons.alarm, color: theme.colorScheme.error), _gap],
                  Text(
                    formatTalk(remote.talkElapsed),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: over ? theme.colorScheme.error : null,
                    ),
                  ),
                  if (over) ...[_gap, Text('Zeit um', style: TextStyle(color: theme.colorScheme.error))],
                ],
              ),
            ),
          ),
        ),
        Flexible(
          child: PopupMenuButton<int>(
            tooltip: 'Zielzeit',
            initialValue: remote.talkTarget,
            onSelected: remote.setTalkTarget,
            itemBuilder: (_) => [
              for (final m in const [0, 5, 10, 15, 20, 30, 45, 60])
                PopupMenuItem(value: m, child: Text(m == 0 ? 'Ohne Ziel' : '$m Minuten')),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    Text(remote.talkTarget == 0 ? 'Ziel aus' : 'Ziel ${remote.talkTarget} min'),
                    const Icon(Icons.arrow_drop_down),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton.filledTonal(
          icon: Icon(remote.talkRunning ? Icons.pause : Icons.play_arrow),
          tooltip: remote.talkRunning ? 'Timer anhalten' : 'Timer starten',
          onPressed: remote.toggleTalk,
        ),
        IconButton(
          icon: const Icon(Icons.replay),
          tooltip: 'Timer zurücksetzen',
          onPressed: remote.resetTalk,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tools = [
      ListenableBuilder(listenable: remote, builder: (context, _) => _talk(context)),
      _gap,
      _Keys(3, [
        _button('Start F5', () => remote.key('f5', mods: const [])),
        _button('Ab Folie', () => remote.key('f5', mods: const ['shift'])),
        _button('Ende Esc', () => remote.key('escape', mods: const [])),
      ]),
      _gap,
      _Keys(2, [
        _button('Schwarz (B)', () => remote.key('b', mods: const [])),
        _button('Weiß (W)', () => remote.key('w', mods: const [])),
      ]),
      _gap,
      _Keys(3, [
        _button('Laser', () => remote.key('l', mods: const ['ctrl'])),
        _button('Stift', () => remote.key('p', mods: const ['ctrl'])),
        _button('Pfeil', () => remote.key('a', mods: const ['ctrl'])),
      ]),
    ];
    final pad = Touchpad(remote: remote, label: 'Zeiger\nTippen, dann ziehen: zeichnen');
    final slides = SizedBox(
      height: MediaQuery.sizeOf(context).height < 700 ? 80 : 112,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: FilledButton.tonal(
              onPressed: remote.previousSlide,
              child: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Zurück', style: TextStyle(fontSize: 18)),
              ),
            ),
          ),
          _gap,
          Expanded(
            flex: 2,
            child: FilledButton(
              onPressed: remote.nextSlide,
              child: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Weiter', style: TextStyle(fontSize: 24)),
              ),
            ),
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxHeight < 220) {
          return SingleChildScrollView(child: Column(children: [slides, _gap, ...tools]));
        }
        if (box.maxWidth > box.maxHeight && box.maxWidth >= 480) {
          return Row(
            children: [
              Expanded(child: SingleChildScrollView(child: Column(children: tools))),
              _gap,
              Expanded(child: Column(children: [Expanded(child: pad), _gap, slides])),
            ],
          );
        }
        // Auf niedrigen Bildschirmen scrollen die Werkzeuge; Weiter/Zurück bleiben stehen.
        return Column(
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(child: Column(children: [...tools, _gap])),
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 120), child: pad),
                  ),
                ],
              ),
            ),
            _gap,
            slides,
          ],
        );
      },
    );
  }
}

/// Die drei Reiter mit Navigation: unten im Hochformat, links im Querformat.
class ControlTabs extends StatelessWidget {
  const ControlTabs({
    super.key,
    required this.remote,
    required this.textController,
    required this.onLock,
    this.banners = const [],
  });

  final Remote remote;
  final TextEditingController textController;
  final VoidCallback onLock;
  final List<Widget> banners;

  static const _tabs = [
    (Icons.mouse_outlined, 'Maus'),
    (Icons.keyboard_outlined, 'Tastatur'),
    (Icons.slideshow, 'Präsentation'),
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: remote,
      builder: (context, _) {
        final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
        final content = Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              ...banners,
              Expanded(
                child: switch (remote.tab) {
                  1 => KeyboardTab(remote: remote, controller: textController),
                  2 => PresentationTab(remote: remote),
                  _ => MouseTab(remote: remote, onLock: onLock),
                },
              ),
            ],
          ),
        );
        if (wide) {
          return SafeArea(
            top: false,
            child: Row(
              children: [
                NavigationRail(
                  scrollable: true,
                  selectedIndex: remote.tab,
                  onDestinationSelected: remote.selectTab,
                  labelType: NavigationRailLabelType.all,
                  groupAlignment: 0,
                  minWidth: 88,
                  destinations: [
                    for (final t in _tabs)
                      NavigationRailDestination(icon: Icon(t.$1), label: Text(t.$2)),
                  ],
                ),
                Expanded(child: content),
              ],
            ),
          );
        }
        return Column(
          children: [
            Expanded(child: content),
            NavigationBar(
              height: 68,
              selectedIndex: remote.tab,
              onDestinationSelected: remote.selectTab,
              destinations: [
                for (final t in _tabs) NavigationDestination(icon: Icon(t.$1), label: t.$2),
              ],
            ),
          ],
        );
      },
    );
  }
}

Future<void> showRemoteSettings(BuildContext context, Remote remote) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => ListenableBuilder(
        listenable: remote,
        builder: (context, _) {
          Widget toggle(String title, bool value, ValueChanged<bool> onChanged, [String? subtitle]) =>
              SwitchListTile(
                title: Text(title),
                subtitle: subtitle == null ? null : Text(subtitle),
                value: value,
                onChanged: onChanged,
              );
          return SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('Einstellungen', style: Theme.of(context).textTheme.titleLarge),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('Zeigergeschwindigkeit: ${remote.speed.toStringAsFixed(1)}×'),
                  ),
                  Slider(
                    min: 0.5,
                    max: 4,
                    divisions: 35,
                    value: remote.speed,
                    semanticFormatterCallback: (v) => '${v.toStringAsFixed(1)}-fach',
                    onChanged: (v) => remote.set(speed: v),
                  ),
                  toggle('Beschleunigung', remote.acceleration, (v) => remote.set(acceleration: v),
                      'Schnelle Bewegungen reichen weiter'),
                  toggle('Scrollrichtung umkehren', remote.invertScroll,
                      (v) => remote.set(invertScroll: v)),
                  toggle('Vibration beim Klick', remote.haptics, (v) => remote.set(haptics: v)),
                  toggle('Bildschirm anlassen', remote.keepScreenOn,
                      (v) => remote.set(keepScreenOn: v), 'Solange ein PC verbunden ist'),
                  toggle('Lautstärketasten steuern den PC', remote.volumeKeys,
                      (v) => remote.set(volumeKeys: v),
                      'Im Reiter Präsentation: Lauter = Weiter, Leiser = Zurück'),
                ],
              ),
            ),
          );
        },
      ),
    );
