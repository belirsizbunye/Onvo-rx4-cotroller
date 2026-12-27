import 'package:flutter_blue_plus/flutter_blue_plus.dart';

// Scooter karakteristikleri (orijinal uygulamanın BleManager sınıfından)
final Guid writeUuid = Guid('00008877-0000-1000-8000-00805f9b34fb');
final Guid notifyUuid = Guid('00008888-0000-1000-8000-00805f9b34fb');

/// Orijinal uygulamadaki Command.java sabitleri (eski donanım).
class Cmd {
  static const loop = 'FF55010055'; // her 2 sn gönderilen canlı tutma
  static const hwVersion = 'FF552600CF';
  static const init28 = 'FF552801007D';

  static const lock = 'FF551701026E';
  static const unlock = 'FF551701016D';
  static const lightOn = 'FF552401017A';
  static const lightOff = 'FF5524010079';
  static const cruiseOn = 'FF551D010173';
  static const cruiseOff = 'FF551D010274';
  static const unitKm = 'FF551801016E';
  static const unitMile = 'FF551801026F';

  static const gears = <String, String>{
    'P': 'FF551F010175',
    'D1': 'FF551F010276',
    'D2': 'FF551F010377',
    'D3': 'FF551F010478',
    'D4': 'FF551F010579',
    'D5': 'FF551F010680',
  };

  /// Komut numarası, scooter'ın bildirdiği kademeden 1 eksiktir:
  /// komut 1 -> Eco, komut 2 -> D, komut 3 -> S (bildirilen değer 2, 3, 4).
  /// Gerçek kullanımla doğrulandı.
  static const levels = <String, String>{
    'Eco': 'FF551F010175',
    'D': 'FF551F010276',
    'S': 'FF551F010377',
  };

  /// Ambiyans ışığı efekti (orijinaldeki eski donanım komutu, her gönderimde sıradaki efekt).
  static const ambientEffect = 'FF5519010270';

  static const bootZero = 'FF551A010170';
  static const bootPush = 'FF551A010271';
  static const selfTest = 'FF551E02000074';
}

List<int> hexToBytes(String s) {
  final c = s.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
  final out = <int>[];
  for (var i = 0; i + 1 < c.length; i += 2) {
    out.add(int.parse(c.substring(i, i + 2), radix: 16));
  }
  return out;
}

String bytesToHex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join(' ').toUpperCase();

/// Çerçeve: FF 55 [komut] [uzunluk] [veri...] [checksum]
/// checksum = önceki tüm baytların toplamının son baytı.
List<int> withChecksum(List<int> frameWithoutChecksum) {
  final sum = frameWithoutChecksum.fold<int>(0, (a, x) => a + x) & 0xFF;
  return [...frameWithoutChecksum, sum];
}

class Frame {
  final int cmd;
  final List<int> data;
  final bool checksumOk;
  final List<int> raw;
  Frame(this.cmd, this.data, this.checksumOk, this.raw);
}

class FrameParser {
  final List<int> _buf = [];

  List<Frame> add(List<int> chunk) {
    _buf.addAll(chunk);
    final out = <Frame>[];
    while (true) {
      while (_buf.length >= 2 &&
          !(_buf[0] == 0xFF && (_buf[1] == 0x55 || _buf[1] == 0xAA))) {
        _buf.removeAt(0);
      }
      if (_buf.length == 1 && _buf[0] != 0xFF) _buf.clear();
      if (_buf.length < 4) break;
      final len = _buf[3];
      final total = 5 + len;
      if (_buf.length < total) break;
      final raw = List<int>.from(_buf.sublist(0, total));
      _buf.removeRange(0, total);
      final sum =
          raw.sublist(0, total - 1).fold<int>(0, (a, x) => a + x) & 0xFF;
      out.add(Frame(raw[2], raw.sublist(4, 4 + len), sum == raw[total - 1], raw));
    }
    return out;
  }
}

class Telemetry {
  double speed = 0; // km/s
  int? battery; // %
  int? temp; // °C
  double trip = 0; // km
  double total = 0; // km
  String gear = '-';
  int gearNo = 0;
  int driveMinutes = 0;
  int? voltage;
  double? wheelInch;
  bool? cruise;
  int? bootMode; // 1 sıfırdan, 2 itmeli
  int? unit; // 1 km, 2 mil
  bool? locked;
  bool? light;
  String lockRaw = '-';
  bool newHardware = false;
}

/// Şifreli kilit açma (komut 0x25). Orijinal koddan çıkarım:
/// FF 55 25 06 00 00 [d1] [d2] [d3] [d4] CHK, her rakam ayrı bayt (0x00-0x09).
List<int> unlockPinFrame(String pin) {
  final digits = pin.split('').map((c) => int.parse(c)).toList();
  return withChecksum([0xFF, 0x55, 0x25, 0x06, 0x00, 0x00, ...digits]);
}
