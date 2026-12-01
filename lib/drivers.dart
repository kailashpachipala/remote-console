import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'bt_hid.dart';
import 'core.dart';

TvDriver driverFor(TvDevice d) {
  if (d.btAddress != null) return BtDriver(d.btAddress!);
  switch (d.brand) {
    case Brand.roku:
      return RokuDriver(d.ip!);
    case Brand.samsung:
      return SamsungDriver(d.ip!);
    case Brand.lg:
      return LgDriver(d.ip!);
    case Brand.pc:
      return PcDriver(d.ip!);
    default:
      return AndroidTvDriver(d.ip!);
  }
}

// ---------------------------------------------------------------- Roku (HTTP)
class RokuDriver extends TvDriver {
  RokuDriver(this.ip);
  final String ip;

  static const _keys = {
    TvKey.power: 'Power', TvKey.up: 'Up', TvKey.down: 'Down', TvKey.left: 'Left',
    TvKey.right: 'Right', TvKey.ok: 'Select', TvKey.back: 'Back', TvKey.home: 'Home',
    TvKey.menu: 'Info', TvKey.volUp: 'VolumeUp', TvKey.volDown: 'VolumeDown',
    TvKey.mute: 'VolumeMute', TvKey.chUp: 'ChannelUp', TvKey.chDown: 'ChannelDown',
    TvKey.playPause: 'Play', TvKey.source: 'InputHDMI1', TvKey.backspace: 'Backspace',
  };

  Future<void> _post(String path) =>
      http.post(Uri.parse('http://$ip:8060/$path')).timeout(const Duration(seconds: 4));

  @override
  Future<void> connect(void Function(String) status) async {
    final r = await http
        .get(Uri.parse('http://$ip:8060/query/device-info'))
        .timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) throw 'The Roku did not answer.';
  }

  @override
  Future<void> key(TvKey k) async {
    final n = _keys[k];
    if (n != null) await _post('keypress/$n');
  }

  @override
  Future<void> text(String s) async {
    for (final r in s.runes) {
      await _post('keypress/Lit_${Uri.encodeComponent(String.fromCharCode(r))}');
    }
  }

  @override
  Future<void> close() async {}
}

// ---------------------------------------------------------- Samsung (Tizen WS)
class SamsungDriver extends TvDriver {
  SamsungDriver(this.ip);
  final String ip;
  WebSocket? _ws;

  static const _keys = {
    TvKey.power: 'KEY_POWER', TvKey.up: 'KEY_UP', TvKey.down: 'KEY_DOWN',
    TvKey.left: 'KEY_LEFT', TvKey.right: 'KEY_RIGHT', TvKey.ok: 'KEY_ENTER',
    TvKey.back: 'KEY_RETURN', TvKey.home: 'KEY_HOME', TvKey.menu: 'KEY_MENU',
    TvKey.volUp: 'KEY_VOLUP', TvKey.volDown: 'KEY_VOLDOWN', TvKey.mute: 'KEY_MUTE',
    TvKey.chUp: 'KEY_CHUP', TvKey.chDown: 'KEY_CHDOWN', TvKey.playPause: 'KEY_PLAY',
    TvKey.source: 'KEY_SOURCE',
  };

  @override
  Future<void> connect(void Function(String) status) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('samsung_$ip');
    final name = base64Encode(utf8.encode('TV Console'));
    final url = 'wss://$ip:8002/api/v2/channels/samsung.remote.control?name=$name'
        '${saved != null ? '&token=$saved' : ''}';
    final client = HttpClient()..badCertificateCallback = (_, __, ___) => true;
    _ws = await WebSocket.connect(url, customClient: client).timeout(const Duration(seconds: 6));

    final ready = Completer<void>();
    _ws!.listen((m) {
      try {
        final j = jsonDecode(m as String) as Map;
        if (j['event'] == 'ms.channel.connect') {
          final t = (j['data'] as Map?)?['token'];
          if (t != null) prefs.setString('samsung_$ip', '$t');
          if (!ready.isCompleted) ready.complete();
        }
      } catch (_) {}
    }, onDone: () {
      if (!ready.isCompleted) ready.completeError('The TV closed the connection.');
    });
    status('Accept the connection on your TV');
    await ready.future.timeout(const Duration(seconds: 30),
        onTimeout: () => throw 'No answer. Choose Allow on the TV screen and try again.');
  }

  void _send(Map<String, dynamic> params) =>
      _ws?.add(jsonEncode({'method': 'ms.remote.control', 'params': params}));

  @override
  Future<void> key(TvKey k) async {
    final n = _keys[k];
    if (n == null) return;
    _send({'Cmd': 'Click', 'DataOfCmd': n, 'Option': 'false', 'TypeOfRemote': 'SendRemoteKey'});
  }

  @override
  Future<void> text(String s) async => _send({
        'Cmd': base64Encode(utf8.encode(s)),
        'DataOfCmd': 'base64',
        'TypeOfRemote': 'SendInputString',
      });

  @override
  Future<void> close() async => _ws?.close();
}

// ------------------------------------------------------------- LG (webOS WS)
class LgDriver extends TvDriver {
  LgDriver(this.ip);
  final String ip;
  WebSocket? _ws, _ptr;
  final _wait = <String, Completer<Map>>{};
  int _n = 0;

  static const _keys = {
    TvKey.up: 'UP', TvKey.down: 'DOWN', TvKey.left: 'LEFT', TvKey.right: 'RIGHT',
    TvKey.ok: 'ENTER', TvKey.back: 'BACK', TvKey.home: 'HOME', TvKey.menu: 'MENU',
    TvKey.volUp: 'VOLUMEUP', TvKey.volDown: 'VOLUMEDOWN', TvKey.mute: 'MUTE',
    TvKey.chUp: 'CHANNELUP', TvKey.chDown: 'CHANNELDOWN', TvKey.playPause: 'PLAY',
    TvKey.backspace: 'DELETE',
  };

  Future<Map> _req(String uri, [Map<String, dynamic>? payload]) {
    final id = 'r${_n++}';
    final c = Completer<Map>();
    _wait[id] = c;
    _ws!.add(jsonEncode({
      'type': 'request', 'id': id, 'uri': uri,
      if (payload != null) 'payload': payload,
    }));
    return c.future.timeout(const Duration(seconds: 8));
  }

  @override
  Future<void> connect(void Function(String) status) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('lg_$ip');
    _ws = await WebSocket.connect('ws://$ip:3000').timeout(const Duration(seconds: 6));

    final reg = Completer<void>();
    _ws!.listen((m) {
      final j = jsonDecode(m as String) as Map;
      final id = j['id'];
      final type = j['type'];
      final p = (j['payload'] ?? {}) as Map;
      if (id == 'reg') {
        if (type == 'registered') {
          final k = p['client-key'];
          if (k != null) prefs.setString('lg_$ip', '$k');
          if (!reg.isCompleted) reg.complete();
        } else if (type == 'error' && !reg.isCompleted) {
          reg.completeError('The TV refused the pairing request.');
        }
      } else if (_wait.containsKey(id)) {
        final c = _wait.remove(id)!;
        if (type == 'error') {
          c.completeError('${j['error']}');
        } else {
          c.complete(p);
        }
      }
    }, onDone: () {
      if (!reg.isCompleted) reg.completeError('The TV closed the connection.');
    });

    _ws!.add(jsonEncode({
      'type': 'register', 'id': 'reg',
      'payload': {
        'forcePairing': false,
        'pairingType': 'PROMPT',
        if (saved != null) 'client-key': saved,
        'manifest': {
          'manifestVersion': 1,
          'appVersion': '1.0',
          'permissions': [
            'LAUNCH', 'CONTROL_AUDIO', 'CONTROL_POWER', 'CONTROL_INPUT_TEXT',
            'CONTROL_MOUSE_AND_KEYBOARD', 'CONTROL_INPUT_MEDIA_PLAYBACK',
            'CONTROL_INPUT_TV', 'READ_INSTALLED_APPS', 'READ_CURRENT_CHANNEL',
          ],
        },
      },
    }));
    status('Accept the pairing request on your TV');
    await reg.future.timeout(const Duration(seconds: 40),
        onTimeout: () => throw 'No answer. Choose Yes on the TV screen and try again.');

    final r = await _req('ssap://com.webos.service.networkinput/getPointerInputSocket');
    _ptr = await WebSocket.connect('${r['socketPath']}');
  }

  @override
  Future<void> key(TvKey k) async {
    if (k == TvKey.power) {
      await _req('ssap://system/turnOff');
      return;
    }
    final n = _keys[k];
    if (n != null) _ptr?.add('type:button\nname:$n\n\n');
  }

  @override
  Future<void> text(String s) async {
    await _req('ssap://com.webos.service.ime/insertText', {'text': s, 'replace': 0});
  }

  @override
  Future<void> close() async {
    await _ptr?.close();
    await _ws?.close();
  }
}

// --------------------------------------------------- Android TV (not built in)
class AndroidTvDriver extends TvDriver {
  AndroidTvDriver(this.ip);
  final String ip;

  @override
  Future<void> connect(void Function(String) status) async => throw
      'Android TV needs its pairing-code protocol, which is not built in yet. '
      'Pair this TV over Bluetooth instead.';

  @override
  Future<void> key(TvKey k) async {}
  @override
  Future<void> text(String s) async {}
  @override
  Future<void> close() async {}
}

// -------------------------------------------------- Bluetooth (HID, Android)
class BtDriver extends TvDriver {
  BtDriver(this.address);
  final String address;

  // USB HID keyboard usages
  static const _kb = {
    TvKey.up: 0x52, TvKey.down: 0x51, TvKey.left: 0x50, TvKey.right: 0x4F,
    TvKey.ok: 0x28, TvKey.backspace: 0x2A,
  };
  // USB HID consumer-control usages
  static const _cc = {
    TvKey.power: 0x30, TvKey.home: 0x223, TvKey.back: 0x224, TvKey.menu: 0x40,
    TvKey.volUp: 0xE9, TvKey.volDown: 0xEA, TvKey.mute: 0xE2,
    TvKey.chUp: 0x9C, TvKey.chDown: 0x9D, TvKey.playPause: 0xCD,
  };

  @override
  Future<void> connect(void Function(String) status) async {
    if (!await BtHid.init()) throw 'Bluetooth remote mode is not available on this phone.';
    status('Connecting over Bluetooth\u2026');
    await BtHid.connect(address);
    for (var i = 0; i < 20; i++) {
      if (await BtHid.connected()) return;
      await Future.delayed(const Duration(milliseconds: 500));
    }
    throw 'Could not connect. Pair the phone with the TV in Bluetooth settings first.';
  }

  @override
  Future<void> key(TvKey k) async {
    if (_kb[k] != null) return BtHid.key(0, _kb[k]!);
    if (_cc[k] != null) return BtHid.consumer(_cc[k]!);
  }

  (int, int)? _hid(String ch) {
    final c = ch.codeUnitAt(0);
    if (c >= 97 && c <= 122) return (0, 0x04 + c - 97);
    if (c >= 65 && c <= 90) return (2, 0x04 + c - 65);
    if (c >= 49 && c <= 57) return (0, 0x1E + c - 49);
    if (c == 48) return (0, 0x27);
    return switch (ch) {
      ' ' => (0, 0x2C), '.' => (0, 0x37), ',' => (0, 0x36),
      '-' => (0, 0x2D), '@' => (2, 0x1F), _ => null,
    };
  }

  @override
  Future<void> text(String s) async {
    for (final ch in s.split('')) {
      final h = _hid(ch);
      if (h == null) continue;
      await BtHid.key(h.$1, h.$2);
      await Future.delayed(const Duration(milliseconds: 60));
    }
  }

  @override
  bool get hasMouse => true;

  @override
  Future<void> mouse(int dx, int dy, {int buttons = 0, int wheel = 0}) =>
      BtHid.mouse(buttons, dx.clamp(-127, 127), dy.clamp(-127, 127), wheel.clamp(-127, 127));

  @override
  Future<void> close() async {}
}

// ------------------------------- Computer (Windows, macOS, Linux) over Wi-Fi
/// Talks to the small receiver program in pc_receiver/ running on the computer.
class PcDriver extends TvDriver {
  PcDriver(this.ip);
  final String ip;
  WebSocket? _ws;

  static Future<void> savePin(String ip, String pin) async =>
      (await SharedPreferences.getInstance()).setString('pc_$ip', pin);

  @override
  Future<void> connect(void Function(String) status) async {
    final prefs = await SharedPreferences.getInstance();
    final pin = prefs.getString('pc_$ip');
    if (pin == null) throw const PinRequired();
    _ws = await WebSocket.connect('ws://$ip:8765').timeout(const Duration(seconds: 5));
    final reply = Completer<bool>();
    _ws!.listen((m) {
      try {
        if (!reply.isCompleted) reply.complete((jsonDecode(m as String) as Map)['ok'] == true);
      } catch (_) {}
    }, onDone: () {
      if (!reply.isCompleted) reply.complete(false);
    });
    _ws!.add(jsonEncode({'t': 'hello', 'pin': pin}));
    if (!await reply.future.timeout(const Duration(seconds: 5), onTimeout: () => false)) {
      await prefs.remove('pc_$ip');
      throw const PinRequired(wrong: true);
    }
  }

  void _send(Map<String, dynamic> m) => _ws?.add(jsonEncode(m));

  @override
  Future<void> key(TvKey k) async => _send({'t': 'key', 'k': k.name});

  @override
  Future<void> text(String s) async => _send({'t': 'text', 's': s});

  @override
  bool get hasMouse => true;

  @override
  Future<void> mouse(int dx, int dy, {int buttons = 0, int wheel = 0}) async =>
      _send({'t': 'mouse', 'dx': dx, 'dy': dy, 'b': buttons, 'w': wheel});

  @override
  Future<void> close() async => _ws?.close();
}
