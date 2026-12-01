import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Makes the phone act as a Bluetooth keyboard + media remote + gamepad.
/// Android only (needs API 28+). Implemented in MainActivity.kt.
class BtHid {
  static const _c = MethodChannel('tvconsole/bt');

  static Future<bool> init() async => (await _c.invokeMethod<bool>('init')) ?? false;

  static Future<List<Map<String, String>>> bonded() async {
    final r = await _c.invokeListMethod<Map>('bonded') ?? [];
    return r.map((m) => {'name': '${m['name']}', 'address': '${m['address']}'}).toList();
  }

  static Future<void> discoverable() => _c.invokeMethod('discoverable');

  static Future<bool> connect(String address) async =>
      (await _c.invokeMethod<bool>('connect', {'address': address})) ?? false;

  static Future<bool> connected() async => (await _c.invokeMethod<bool>('connected')) ?? false;

  static Future<void> key(int mod, int code) => _c.invokeMethod('key', {'mod': mod, 'code': code});

  static Future<void> consumer(int usage) => _c.invokeMethod('consumer', {'usage': usage});

  static Future<void> mouse(int buttons, int dx, int dy, int wheel) =>
      _c.invokeMethod('mouse', {'buttons': buttons, 'dx': dx, 'dy': dy, 'wheel': wheel});

  static Future<void> pad(List<int> report) =>
      _c.invokeMethod('pad', {'report': Uint8List.fromList(report)});
}
