import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'bt_hid.dart';
import 'core.dart';
import 'discovery.dart';
import 'drivers.dart';
import 'gamepad.dart';

void main() => runApp(const TvConsoleApp());

class TvConsoleApp extends StatelessWidget {
  const TvConsoleApp({super.key});

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B9D94), brightness: b),
        );
    return MaterialApp(
      title: 'TV Console',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: const HomeScreen(),
    );
  }
}

// ------------------------------------------------------------------- Home
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeState();
}

class _HomeState extends State<HomeScreen> {
  final devices = <TvDevice>[];
  bool scanning = false;
  String? note;

  Future<void> scan() async {
    setState(() {
      devices.removeWhere((d) => !d.isBluetooth);
      scanning = true;
      note = null;
    });
    await discoverWifi().forEach((d) {
      if (mounted) setState(() => devices.add(d));
    });
    if (!mounted) return;
    setState(() {
      scanning = false;
      if (devices.where((d) => !d.isBluetooth).isEmpty) {
        note = 'Nothing found. Check that your phone and the TV or computer are on the same Wi\u2011Fi.';
      }
    });
  }

  Future<void> bluetooth() async {
    final st = await [Permission.bluetoothConnect, Permission.bluetoothScan].request();
    if (st.values.any((s) => !s.isGranted)) {
      setState(() => note = 'Allow Bluetooth permission to continue.');
      return;
    }
    if (!await BtHid.init()) {
      setState(() => note = 'This phone does not support Bluetooth remote mode (needs Android 9+).');
      return;
    }
    final list = await BtHid.bonded();
    setState(() {
      devices.removeWhere((d) => d.isBluetooth);
      for (final b in list) {
        devices.add(TvDevice(
            name: b['name']!, brand: Brand.bluetooth, btAddress: b['address'], detail: 'Paired device'));
      }
      note = list.isEmpty
          ? 'No paired devices yet. Tap Make discoverable, then add this phone from the TV\u2019s Bluetooth settings.'
          : 'Pick your TV from the paired devices below.';
    });
  }

  Future<void> open(TvDevice d) async {
    final driver = driverFor(d);
    final status = ValueNotifier<String>('Connecting\u2026');
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: ValueListenableBuilder<String>(
          valueListenable: status,
          builder: (_, s, __) => Row(children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(child: Text(s)),
          ]),
        ),
      ),
    );
    try {
      await driver.connect((s) => status.value = s);
      if (!mounted) return;
      Navigator.pop(context);
      await Navigator.push(
          context, MaterialPageRoute(builder: (_) => RemoteScreen(device: d, driver: driver)));
    } catch (e) {
      if (!mounted) return;
      Navigator.pop(context);
      if (e is PinRequired) {
        final pin = await _askPin(e.wrong);
        if (pin != null && pin.isNotEmpty) {
          await PcDriver.savePin(d.ip!, pin);
          if (mounted) open(d);
        }
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<String?> _askPin(bool wrong) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Enter the PIN'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            helperText: wrong ? 'That PIN was wrong.' : 'Shown in the receiver window on your computer.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: const Text('Connect')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('TV Console')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        FilledButton.icon(
          onPressed: scanning ? null : scan,
          icon: const Icon(Icons.wifi_find),
          label: Text(scanning ? 'Scanning Wi\u2011Fi\u2026' : 'Scan Wi\u2011Fi for TVs and computers'),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: bluetooth,
              icon: const Icon(Icons.bluetooth),
              label: const Text('Bluetooth'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => BtHid.discoverable(),
              icon: const Icon(Icons.visibility),
              label: const Text('Make discoverable'),
            ),
          ),
        ]),
        if (note != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(note!)),
        const SizedBox(height: 12),
        for (final d in devices)
          Card(
            child: ListTile(
              leading: Icon(d.isBluetooth ? Icons.bluetooth : d.brand == Brand.pc ? Icons.laptop : Icons.tv),
              title: Text(d.name),
              subtitle: Text('${d.brand.label} \u00b7 ${d.detail}'),
              trailing: Chip(label: Text(d.transport)),
              onTap: () => open(d),
            ),
          ),
      ]),
    );
  }
}

// ----------------------------------------------------------------- Remote
class RemoteScreen extends StatefulWidget {
  const RemoteScreen({super.key, required this.device, required this.driver});
  final TvDevice device;
  final TvDriver driver;
  @override
  State<RemoteScreen> createState() => _RemoteState();
}

class _RemoteState extends State<RemoteScreen> {
  final text = TextEditingController();

  @override
  void dispose() {
    widget.driver.close();
    text.dispose();
    super.dispose();
  }

  Future<void> _do(Future<void> Function() f) async {
    HapticFeedback.selectionClick();
    try {
      await f();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Widget _k(TvKey k, {IconData? icon, String? label, double w = 72}) => Padding(
        padding: const EdgeInsets.all(4),
        child: SizedBox(
          width: w,
          height: 56,
          child: FilledButton.tonal(
            style: FilledButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => _do(() => widget.driver.key(k)),
            child: icon != null ? Icon(icon) : Text(label!),
          ),
        ),
      );

  Widget _row(List<Widget> c) => Row(mainAxisAlignment: MainAxisAlignment.center, children: c);

  void _gamepad() {
    if (widget.driver is! BtDriver) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('The gamepad works over Bluetooth only. Pair the TV over Bluetooth to play.')));
      return;
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => const GamepadScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: widget.driver.hasMouse ? 3 : 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.device.name),
          actions: [
            IconButton(
                tooltip: 'Gamepad', icon: const Icon(Icons.sports_esports), onPressed: _gamepad),
          ],
          bottom: TabBar(tabs: [
            const Tab(text: 'Remote'),
            const Tab(text: 'Keyboard'),
            if (widget.driver.hasMouse) const Tab(text: 'Trackpad'),
          ]),
        ),
        body: TabBarView(children: [_remote(), _keyboard(), if (widget.driver.hasMouse) _trackpad()]),
      ),
    );
  }

  Widget _remote() => ListView(padding: const EdgeInsets.all(16), children: [
        _row([
          _k(TvKey.power, icon: Icons.power_settings_new),
          _k(TvKey.source, label: 'Input'),
        ]),
        const SizedBox(height: 8),
        _row([_k(TvKey.up, icon: Icons.keyboard_arrow_up)]),
        _row([
          _k(TvKey.left, icon: Icons.keyboard_arrow_left),
          _k(TvKey.ok, label: 'OK'),
          _k(TvKey.right, icon: Icons.keyboard_arrow_right),
        ]),
        _row([_k(TvKey.down, icon: Icons.keyboard_arrow_down)]),
        const SizedBox(height: 8),
        _row([
          _k(TvKey.back, icon: Icons.arrow_back),
          _k(TvKey.home, icon: Icons.home),
          _k(TvKey.menu, icon: Icons.menu),
        ]),
        const SizedBox(height: 8),
        _row([
          _k(TvKey.volDown, icon: Icons.volume_down),
          _k(TvKey.mute, icon: Icons.volume_off),
          _k(TvKey.volUp, icon: Icons.volume_up),
        ]),
        _row([
          _k(TvKey.chDown, label: 'CH \u2212'),
          _k(TvKey.playPause, icon: Icons.play_arrow),
          _k(TvKey.chUp, label: 'CH +'),
        ]),
      ]);

  Widget _keyboard() => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          TextField(
            controller: text,
            decoration: const InputDecoration(
                border: OutlineInputBorder(), hintText: 'Type here, then send to the TV'),
            onSubmitted: (_) => _sendText(),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: FilledButton(onPressed: _sendText, child: const Text('Send'))),
            const SizedBox(width: 8),
            OutlinedButton(
                onPressed: () => _do(() => widget.driver.key(TvKey.backspace)),
                child: const Icon(Icons.backspace_outlined)),
            const SizedBox(width: 8),
            OutlinedButton(
                onPressed: () => _do(() => widget.driver.key(TvKey.ok)), child: const Text('Enter')),
          ]),
        ]),
      );

  Future<void> _click(int b) async {
    await widget.driver.mouse(0, 0, buttons: b);
    await widget.driver.mouse(0, 0, buttons: 0);
  }

  Widget _trackpad() => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _click(1),
              onScaleUpdate: (e) {
                final d = e.focalPointDelta;
                if (e.pointerCount >= 2) {
                  widget.driver.mouse(0, 0, wheel: (d.dy / 4).round());
                } else {
                  widget.driver.mouse((d.dx * 1.8).round(), (d.dy * 1.8).round());
                }
              },
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: const Text('Drag to move, tap to click, two fingers to scroll'),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: FilledButton.tonal(onPressed: () => _click(1), child: const Text('Left click'))),
            const SizedBox(width: 8),
            Expanded(child: FilledButton.tonal(onPressed: () => _click(2), child: const Text('Right click'))),
          ]),
        ]),
      );

  void _sendText() {
    final s = text.text;
    if (s.isEmpty) return;
    _do(() => widget.driver.text(s));
    text.clear();
  }
}
