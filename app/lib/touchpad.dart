import 'dart:async';

import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import 'remote.dart';

/// Touchpad mit rohen Zeigerereignissen, damit Ein-, Zwei- und Drei-Finger-Gesten
/// sich nicht gegenseitig verdrängen.
class Touchpad extends StatefulWidget {
  const Touchpad({super.key, required this.remote, required this.label});

  final Remote remote;
  final String label;

  @override
  State<Touchpad> createState() => _TouchpadState();
}

class _TouchpadState extends State<Touchpad> {
  static const _slop = 8.0;
  static const _tapTime = Duration(milliseconds: 300);
  static const _doubleTapTime = Duration(milliseconds: 250);

  final Map<int, Offset> _start = {};
  int _fingers = 0;
  bool _moved = false;
  bool _held = false; // Gedrückthalten hat schon rechtsgeklickt.
  bool _afterTap = false; // Zweites Aufsetzen direkt nach einem Tipp: Ziehen möglich.
  bool _gestureDrag = false;
  Duration _downAt = Duration.zero;
  Timer? _hold;
  Timer? _tapWindow;

  Remote get _remote => widget.remote;

  void _down(PointerDownEvent e) {
    if (_start.isEmpty) {
      _fingers = 0;
      _moved = false;
      _held = false;
      _downAt = e.timeStamp;
      _afterTap = _tapWindow?.isActive ?? false;
      _tapWindow?.cancel();
      _hold = Timer(const Duration(milliseconds: 500), () {
        if (_fingers == 1 && !_moved && !_remote.dragging && !_afterTap) {
          _held = true;
          _remote.click('right');
        }
      });
    } else {
      _hold?.cancel();
    }
    _start[e.pointer] = e.localPosition;
    if (_start.length > _fingers) _fingers = _start.length;
  }

  void _move(PointerMoveEvent e) {
    final start = _start[e.pointer];
    if (start == null || _held) return;
    var delta = e.localDelta;
    if (!_moved) {
      if ((e.localPosition - start).distance < _slop) return;
      _moved = true;
      _hold?.cancel();
      delta = e.localPosition - start;
      if (_afterTap && _fingers == 1) _gestureDrag = _remote.startDrag();
    }
    if (_fingers == 1) {
      _remote.move(delta.dx, delta.dy);
    } else if (_fingers == 2 && _start.length == 2) {
      // Beide Finger melden sich einzeln, deshalb je die Hälfte.
      _remote.scroll(delta.dx / 2, delta.dy / 2);
    }
  }

  void _up(PointerEvent e) {
    if (_start.remove(e.pointer) == null || _start.isNotEmpty) return;
    _hold?.cancel();
    if (_gestureDrag) {
      _gestureDrag = false;
      _remote.endDrag();
      return;
    }
    if (e is PointerCancelEvent || _moved || _held || e.timeStamp - _downAt > _tapTime) return;
    switch (_fingers) {
      case 1:
        _remote.click('left');
        if (!_afterTap) _tapWindow = Timer(_doubleTapTime, () {});
      case 2:
        _remote.click('right');
      case 3:
        _remote.click('middle');
    }
  }

  @override
  void dispose() {
    _hold?.cancel();
    _tapWindow?.cancel();
    // Nicht während des Abbaus benachrichtigen.
    if (_gestureDrag) scheduleMicrotask(_remote.endDrag);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: _remote,
      builder: (context, _) => Semantics(
        label: 'Touchpad',
        // Fängt Wischen ab, damit umgebende Listen nicht mitscrollen.
        child: GestureDetector(
          onVerticalDragUpdate: (_) {},
          onHorizontalDragUpdate: (_) {},
          child: Listener(
            key: const Key('touchpad'),
            behavior: HitTestBehavior.opaque,
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: _up,
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _remote.dragging ? colors.primary : colors.outlineVariant,
                  width: _remote.dragging ? 2 : 1,
                ),
              ),
              child: Text(
                _remote.dragging ? 'Ziehen aktiv\nMaustaste ist gedrückt' : widget.label,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Scrollleiste am Rand: Wischen scrollt fein, Antippen einer Hälfte schrittweise.
class ScrollStrip extends StatelessWidget {
  const ScrollStrip({super.key, required this.remote, required this.axis});

  final Remote remote;
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final vertical = axis == Axis.vertical;
    return Semantics(
      label: vertical ? 'Senkrecht scrollen' : 'Waagerecht scrollen',
      onScrollUp: vertical ? () => remote.scrollStep(0, -3) : null,
      onScrollDown: vertical ? () => remote.scrollStep(0, 3) : null,
      onScrollLeft: vertical ? null : () => remote.scrollStep(-3, 0),
      onScrollRight: vertical ? null : () => remote.scrollStep(3, 0),
      child: LayoutBuilder(
        builder: (context, box) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: vertical ? (d) => remote.scroll(0, d.delta.dy) : null,
          onHorizontalDragUpdate: vertical ? null : (d) => remote.scroll(d.delta.dx, 0),
          onTapUp: (d) {
            final first = vertical
                ? d.localPosition.dy < box.maxHeight / 2
                : d.localPosition.dx < box.maxWidth / 2;
            final step = first ? -3 : 3;
            remote.scrollStep(vertical ? 0 : step, vertical ? step : 0);
          },
          child: Container(
            width: vertical ? 44 : null,
            height: vertical ? null : 44,
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Flex(
              direction: axis,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(vertical ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_left,
                    color: colors.onSurfaceVariant),
                Icon(Icons.drag_handle, size: 18, color: colors.onSurfaceVariant),
                Icon(vertical ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_right,
                    color: colors.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
