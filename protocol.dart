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

  /// DİKKAT: Eco / D / S ile bu komutların eşleşmesi henüz doğrulanmadı.
  /// 0x10 komutu orijinalde Elektrik / Yardımlı / Sürüş modudur.
  /// Test ederken tekerlek havada olmalı. Yanlışsa sadece burayı değiştirin.
  static const modes = <String, String>{
    'Eco': 'FF5510010166',
    'D': 'FF5510010267',
    'S': 'FF5510010368',
  };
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
  bool? light;
  String lockRaw = '-';
  bool newHardware = false;
}
