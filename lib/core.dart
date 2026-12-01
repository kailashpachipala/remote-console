enum TvKey {
  power, up, down, left, right, ok, back, home, menu,
  volUp, volDown, mute, chUp, chDown, playPause, source, backspace,
}

enum Brand { samsung, lg, roku, androidTv, pc, bluetooth }

extension BrandLabel on Brand {
  String get label => switch (this) {
        Brand.samsung => 'Samsung',
        Brand.lg => 'LG',
        Brand.roku => 'Roku',
        Brand.androidTv => 'Android TV',
        Brand.pc => 'Computer',
        Brand.bluetooth => 'Bluetooth',
      };
}

class TvDevice {
  const TvDevice({
    required this.name,
    required this.brand,
    this.ip,
    this.btAddress,
    this.detail = '',
  });

  final String name;
  final Brand brand;
  final String? ip;
  final String? btAddress;
  final String detail;

  bool get isBluetooth => btAddress != null;
  String get transport => isBluetooth ? 'Bluetooth' : 'Wi\u2011Fi';
}

/// One driver per protocol. Each speaks the TV's own language.
abstract class TvDriver {
  /// Connects and pairs. Report progress with [status]; throw a String on failure.
  Future<void> connect(void Function(String) status);
  Future<void> key(TvKey k);
  Future<void> text(String s);
  Future<void> close();

  /// Relative mouse move, click and scroll. Only computers and Bluetooth hosts support it.
  bool get hasMouse => false;
  Future<void> mouse(int dx, int dy, {int buttons = 0, int wheel = 0}) async {}
}

/// Thrown by the computer driver when it needs the pairing PIN shown by the receiver.
class PinRequired {
  const PinRequired({this.wrong = false});
  final bool wrong;
}
