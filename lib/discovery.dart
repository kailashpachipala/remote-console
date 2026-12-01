import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:multicast_dns/multicast_dns.dart';

import 'core.dart';

/// Scans the local Wi-Fi for TVs using SSDP (Samsung, LG, Roku, Sony...) and
/// mDNS (Android TV / Google TV). Emits each TV once, as soon as it is identified.
Stream<TvDevice> discoverWifi() {
  final out = StreamController<TvDevice>();
  final seen = <String>{};
  void add(TvDevice d) {
    if (d.ip != null && seen.add(d.ip!) && !out.isClosed) out.add(d);
  }

  Future.wait([_ssdp(add), _mdns(add)]).whenComplete(out.close);
  return out.stream;
}

Future<void> _ssdp(void Function(TvDevice) add) async {
  final found = <String, String>{}; // ip -> description URL
  try {
    final sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    sock.listen((e) {
      if (e != RawSocketEvent.read) return;
      final p = sock.receive();
      if (p == null) return;
      final txt = utf8.decode(p.data, allowMalformed: true);
      final loc = RegExp(r'location:\s*(\S+)', caseSensitive: false).firstMatch(txt)?.group(1);
      if (loc != null) found[p.address.address] = loc;
    });
    const msg = 'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n'
        'MAN: "ssdp:discover"\r\nMX: 2\r\nST: ssdp:all\r\n\r\n';
    for (var i = 0; i < 3; i++) {
      sock.send(utf8.encode(msg), InternetAddress('239.255.255.250'), 1900);
      await Future.delayed(const Duration(milliseconds: 700));
    }
    await Future.delayed(const Duration(seconds: 3));
    sock.close();
  } catch (_) {}
  await Future.wait(found.entries.map((e) => _classify(e.key, e.value, add)));
}

Future<void> _classify(String ip, String location, void Function(TvDevice) add) async {
  try {
    final r = await http.get(Uri.parse(location)).timeout(const Duration(seconds: 3));
    final body = r.body;
    String tag(String t) =>
        RegExp('<$t>([^<]*)</$t>', caseSensitive: false).firstMatch(body)?.group(1)?.trim() ?? '';
    final maker = tag('manufacturer').toLowerCase();
    final name = tag('friendlyName');

    if (location.contains(':8060') || body.toLowerCase().contains('roku')) {
      add(TvDevice(name: name.isEmpty ? 'Roku' : name, brand: Brand.roku, ip: ip, detail: 'Roku ECP'));
    } else if (maker.contains('samsung')) {
      add(TvDevice(name: name.isEmpty ? 'Samsung TV' : name, brand: Brand.samsung, ip: ip, detail: 'Tizen'));
    } else if (maker.contains('lg')) {
      add(TvDevice(name: name.isEmpty ? 'LG TV' : name, brand: Brand.lg, ip: ip, detail: 'webOS'));
    } else if (['sony', 'tcl', 'xiaomi', 'philips', 'hisense', 'sharp', 'google', 'nvidia']
        .any(maker.contains)) {
      add(TvDevice(name: name.isEmpty ? 'Android TV' : name, brand: Brand.androidTv, ip: ip, detail: 'Android TV'));
    }
  } catch (_) {}
}

Future<void> _mdns(void Function(TvDevice) add) async {
  final c = MDnsClient();
  const t = Duration(seconds: 4);
  const services = {
    '_androidtvremote2._tcp.local': Brand.androidTv,
    '_tvconsole._tcp.local': Brand.pc,
  };
  try {
    await c.start();
    for (final s in services.entries) {
      await for (final ptr in c.lookup<PtrResourceRecord>(
          ResourceRecordQuery.serverPointer(s.key),
          timeout: t)) {
        await for (final srv in c.lookup<SrvResourceRecord>(
            ResourceRecordQuery.service(ptr.domainName),
            timeout: t)) {
          await for (final a in c.lookup<IPAddressResourceRecord>(
              ResourceRecordQuery.addressIPv4(srv.target),
              timeout: t)) {
            add(TvDevice(
              name: ptr.domainName.split('._').first,
              brand: s.value,
              ip: a.address.address,
              detail: s.value == Brand.pc ? 'Receiver app' : 'Android TV Remote',
            ));
          }
        }
      }
    }
  } catch (_) {
  } finally {
    c.stop();
  }
}
