import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'bt_hid.dart';

/// Landscape controller. Sends a 7-byte HID gamepad report:
/// [buttons lo, buttons hi, hat, leftX, leftY, rightX, rightY]
class GamepadScreen extends StatefulWidget {
  const GamepadScreen({super.key});
  @override
  State<GamepadScreen> createState() => _GamepadState();
}

class _GamepadState extends State<GamepadScreen> {
  int _btn = 0;
  bool _u = false, _d = false, _l = false, _r = false;
  double _lx = 0, _ly = 0, _rx = 0, _ry = 0;
  String _last = 'Ready';

  // button bit positions
  static const a = 0, b = 1, x = 2, y = 3, lb = 4, rb = 5, lt = 6, rt = 7,
      select = 8, start = 9, home = 10;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(
        [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  int _hat() {
    final dx = (_r ? 1 : 0) - (_l ? 1 : 0), dy = (_d ? 1 : 0) - (_u ? 1 : 0);
    const t = {'0,-1': 1, '1,-1': 2, '1,0': 3, '1,1': 4, '0,1': 5, '-1,1': 6, '-1,0': 7, '-1,-1': 8};
    return t['$dx,$dy'] ?? 0;
  }

  int _ax(double v) => (v.clamp(-1.0, 1.0) * 127).round() & 0xFF;

  void _push() => BtHid.pad([
        _btn & 0xFF, (_btn >> 8) & 0xFF, _hat(), _ax(_lx), _ax(_ly), _ax(_rx), _ax(_ry),
      ]);

  void _button(int bit, String name, bool on) {
    setState(() {
      _btn = on ? _btn | (1 << bit) : _btn & ~(1 << bit);
      if (on) _last = name;
    });
    if (on) HapticFeedback.selectionClick();
    _push();
  }

  void _dir(String name, bool on) {
    setState(() {
      switch (name) {
        case 'Up': _u = on;
        case 'Down': _d = on;
        case 'Left': _l = on;
        case 'Right': _r = on;
      }
      if (on) _last = name;
    });
    if (on) HapticFeedback.selectionClick();
    _push();
  }

  void _stick(bool left, double dx, double dy) {
    setState(() {
      if (left) { _lx = dx; _ly = dy; } else { _rx = dx; _ry = dy; }
    });
    _push();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0E14),
      body: LayoutBuilder(builder: (context, box) {
        final w = min(box.maxWidth, box.maxHeight * 2);
        final u = w / 100;

        Widget at(double cx, double cy, double ww, double hh, Widget c) => Positioned(
              left: (cx - ww / 2) * u, top: (cy - hh / 2) * u,
              width: ww * u, height: hh * u, child: c);

        Widget btn(String label, int bit, {Color? fg, bool round = false, double fs = 2}) =>
            _Pad(label: label, fg: fg, round: round, size: fs * u,
                onChange: (on) => _button(bit, label, on));

        Widget dpad(String name, IconData i) => _Pad(
            label: '', icon: i, size: 2.6 * u, onChange: (on) => _dir(name, on));

        return Center(
          child: SizedBox(
            width: w, height: w / 2,
            child: Stack(children: [
              at(15, 31, 22, 40, _blob(const Color(0xFF5E1522), 11 * u)),
              at(85, 31, 22, 40, _blob(const Color(0xFF5E1522), 11 * u)),
              at(50, 26, 88, 36, DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16 * u),
                  gradient: const LinearGradient(
                      begin: Alignment.topLeft, end: Alignment.bottomRight,
                      colors: [Color(0xFFFF4258), Color(0xFFC4102B)]),
                ),
              )),
              at(13, 3.5, 14, 5.5, btn('LT', lt)),
              at(26, 6, 14, 5.5, btn('LB', lb)),
              at(74, 6, 14, 5.5, btn('RB', rb)),
              at(87, 3.5, 14, 5.5, btn('RT', rt)),
              at(50, 2.5, 10, 4, TextButton(
                onPressed: () => Navigator.pop(context),
                style: TextButton.styleFrom(
                    backgroundColor: Colors.white24, foregroundColor: Colors.white,
                    padding: EdgeInsets.zero),
                child: Text('Exit', style: TextStyle(fontSize: 1.8 * u)),
              )),
              at(19, 13, 6, 6, dpad('Up', Icons.arrow_drop_up)),
              at(13, 19, 6, 6, dpad('Left', Icons.arrow_left)),
              at(25, 19, 6, 6, dpad('Right', Icons.arrow_right)),
              at(19, 25, 6, 6, dpad('Down', Icons.arrow_drop_down)),
              at(36, 31, 15, 15, _Stick(size: 15 * u, onMove: (dx, dy) => _stick(true, dx, dy))),
              at(62, 31, 15, 15, _Stick(size: 15 * u, onMove: (dx, dy) => _stick(false, dx, dy))),
              at(81, 13, 6, 6, btn('Y', y, fg: const Color(0xFFF2C230), round: true, fs: 2.4)),
              at(75, 19, 6, 6, btn('X', x, fg: const Color(0xFF3AA0FF), round: true, fs: 2.4)),
              at(87, 19, 6, 6, btn('B', b, fg: const Color(0xFFFF4D4D), round: true, fs: 2.4)),
              at(81, 25, 6, 6, btn('A', a, fg: const Color(0xFF4CD964), round: true, fs: 2.4)),
              at(43, 16, 8, 3, btn('Select', select, fs: 1.4)),
              at(57, 16, 8, 3, btn('Start', start, fs: 1.4)),
              at(50, 41, 8, 3, btn('Home', home, fs: 1.4)),
              at(50, 47.2, 40, 3, Center(
                child: Text(_last, style: TextStyle(color: Colors.white70, fontSize: 2 * u)),
              )),
            ]),
          ),
        );
      }),
    );
  }

  Widget _blob(Color c, double r) =>
      DecoratedBox(decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(r)));
}

/// A button that reports press and release, so several can be held at once.
class _Pad extends StatefulWidget {
  const _Pad({
    required this.label, required this.onChange, required this.size,
    this.fg, this.round = false, this.icon,
  });
  final String label;
  final IconData? icon;
  final Color? fg;
  final bool round;
  final double size;
  final void Function(bool on) onChange;
  @override
  State<_Pad> createState() => _PadState();
}

class _PadState extends State<_Pad> {
  bool _down = false;
  void _set(bool v) {
    if (_down == v) return;
    setState(() => _down = v);
    widget.onChange(v);
  }

  @override
  Widget build(BuildContext context) {
    final fg = widget.fg ?? const Color(0xFFE9ECF3);
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _down ? const Color(0xFF3A3F4E) : const Color(0xFF14161C),
          border: Border.all(color: const Color(0xFF2C303C)),
          shape: widget.round ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: widget.round ? null : BorderRadius.circular(widget.size),
        ),
        child: widget.icon != null
            ? Icon(widget.icon, color: fg, size: widget.size * 1.3)
            : Text(widget.label,
                style: TextStyle(color: fg, fontSize: widget.size, fontWeight: FontWeight.w700)),
      ),
    );
  }
}

/// Analog stick. Reports -1..1 on both axes and snaps back on release.
class _Stick extends StatefulWidget {
  const _Stick({required this.size, required this.onMove});
  final double size;
  final void Function(double dx, double dy) onMove;
  @override
  State<_Stick> createState() => _StickState();
}

class _StickState extends State<_Stick> {
  Offset _o = Offset.zero;

  void _update(Offset local) {
    final s = widget.size, m = s * 0.3;
    var v = local - Offset(s / 2, s / 2);
    if (v.distance > m) v = v / v.distance * m;
    setState(() => _o = v);
    widget.onMove(v.dx / m, v.dy / m);
  }

  void _release() {
    setState(() => _o = Offset.zero);
    widget.onMove(0, 0);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size, k = s * 0.66;
    return Listener(
      onPointerDown: (e) => _update(e.localPosition),
      onPointerMove: (e) => _update(e.localPosition),
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF181B22),
          boxShadow: const [
            BoxShadow(color: Color(0x9946AAFF), blurRadius: 10, spreadRadius: 2),
          ],
        ),
        child: Stack(children: [
          Positioned(
            left: s / 2 - k / 2 + _o.dx, top: s / 2 - k / 2 + _o.dy, width: k, height: k,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                    center: Alignment(-.3, -.4), colors: [Color(0xFF555A6A), Color(0xFF14161C)]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
