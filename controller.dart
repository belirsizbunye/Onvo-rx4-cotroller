import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'protocol.dart';

class ScooterController extends ChangeNotifier {
  BluetoothDevice? device;
  BluetoothCharacteristic? _w;
  BluetoothCharacteristic? _n;
  StreamSubscription? _dataSub;
  StreamSubscription? _connSub;
  Timer? _loop;
  final FrameParser _parser = FrameParser();

  final Telemetry t = Telemetry();
  final List<String> log = [];
  bool connected = false;
  String status = 'Bağlı değil';

  String lastSent = '-';
  int pinAttempts = 0;
  Completer<void>? _w25;

  String _ts() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(n.minute)}:${two(n.second)}';
  }

  void _addLog(String s) {
    log.add('${_ts()} $s');
    if (log.length > 200) log.removeAt(0);
  }

  Future<void> connect(BluetoothDevice d) async {
    status = 'Bağlanıyor...';
    notifyListeners();
    try {
      await d.connect(timeout: const Duration(seconds: 15));
      device = d;
      _connSub = d.connectionState.listen((s) {
        if (s == BluetoothConnectionState.disconnected) {
          _cleanup('Bağlantı koptu');
        }
      });
      final services = await d.discoverServices();
      for (final s in services) {
        for (final c in s.characteristics) {
          if (c.uuid == writeUuid) _w = c;
          if (c.uuid == notifyUuid) _n = c;
        }
      }
      if (_w == null || _n == null) {
        throw 'Scooter karakteristikleri bulunamadı (8877 / 8888)';
      }
      await _n!.setNotifyValue(true);
      _dataSub = _n!.onValueReceived.listen(_onData);
      connected = true;
      status = 'Bağlandı';
      _addLog('Bağlandı: ${d.remoteId}');
      notifyListeners();
      await sendHex(Cmd.hwVersion);
      await sendHex(Cmd.init28);
      _loop = Timer.periodic(const Duration(seconds: 2), (_) {
        sendHex(Cmd.loop, quiet: true);
      });
    } catch (e) {
      _cleanup('Hata: $e');
    }
  }

  void _cleanup(String msg) {
    _loop?.cancel();
    _dataSub?.cancel();
    _connSub?.cancel();
    _loop = null;
    _dataSub = null;
    _connSub = null;
    _w = null;
    _n = null;
    connected = false;
    status = msg;
    _addLog(msg);
    notifyListeners();
  }

  Future<void> disconnect() async {
    final d = device;
    _cleanup('Bağlı değil');
    try {
      await d?.disconnect();
    } catch (_) {}
  }

  Future<void> sendBytes(List<int> bytes, {bool quiet = false}) async {
    final w = _w;
    if (w == null) return;
    try {
      final noResp = !w.properties.write && w.properties.writeWithoutResponse;
      await w.write(bytes, withoutResponse: noResp);
      if (!quiet) {
        lastSent = '${_ts()}  ${bytesToHex(bytes)}';
        _addLog('→ ${bytesToHex(bytes)}');
        notifyListeners();
      }
    } catch (e) {
      _addLog('Gönderilemedi: $e');
      notifyListeners();
    }
  }

  /// Şifre değiştirme = yeni şifreyle kilitleme (orijinal uygulamadaki akış):
  /// 1) 00 01 + şifre, 2) scooter yanıtlayınca 01 01 + şifre.
  Future<String> lockWithNewPin(String pin) async {
    if (!connected) return 'Bağlı değil.';
    final digits = pin.split('').map((c) => int.parse(c)).toList();
    _w25 = Completer<void>();
    await sendBytes(withChecksum([0xFF, 0x55, 0x25, 0x06, 0x00, 0x01, ...digits]));
    try {
      await _w25!.future.timeout(const Duration(seconds: 3));
    } catch (_) {
      _w25 = null;
      return 'Scooter yanıt vermedi, şifre değiştirilmedi.';
    }
    _w25 = null;
    await sendBytes(withChecksum([0xFF, 0x55, 0x25, 0x06, 0x01, 0x01, ...digits]));
    return 'Komut gönderildi. Scooter yeni şifreyle kilitlenmeli.';
  }

  Future<void> sendHex(String hex, {bool quiet = false}) =>
      sendBytes(hexToBytes(hex), quiet: quiet);

  void _onData(List<int> v) {
    _addLog('← ${bytesToHex(v)}');
    for (final f in _parser.add(v)) {
      _handle(f);
    }
    notifyListeners();
  }

  int _be(List<int> d, int from, int to) {
    var r = 0;
    for (var i = from; i < to && i < d.length; i++) {
      r = (r << 8) | d[i];
    }
    return r;
  }

  String _gearName(int v) {
    const names = {1: 'P', 2: 'Eco', 3: 'D', 4: 'S', 5: 'D4', 6: 'D5'};
    return names[v] ?? '?';
  }

  void _handle(Frame f) {
    final d = f.data;
    switch (f.cmd) {
      case 0x02:
        if (d.length == 8) t.newHardware = true;
        break;
      case 0x0A:
        t.speed = _be(d, 0, d.length) / 1000.0;
        break;
      case 0x0B:
        t.trip = _be(d, 0, d.length) / 1000.0;
        break;
      case 0x0C:
        t.total = _be(d, 0, d.length) / 1000.0;
        break;
      case 0x0D:
        t.battery = _be(d, 0, d.length).clamp(0, 100);
        break;
      case 0x11:
        t.temp = _be(d, 0, d.length);
        break;
      case 0x17:
        t.lockRaw = bytesToHex(d);
        if (d.isNotEmpty) t.locked = d[0] == 2 ? true : (d[0] == 1 ? false : null);
        if (t.locked == false) pinAttempts = 0;
        break;
      case 0x18:
        if (d.isNotEmpty) t.unit = d[0];
        break;
      case 0x1A:
        if (d.isNotEmpty) t.bootMode = d[0];
        break;
      case 0x1B:
        if (d.isNotEmpty) {
          const v = {1: 24, 2: 36, 3: 48, 4: 60};
          t.voltage = v[d[0]];
        }
        break;
      case 0x1C:
        t.wheelInch = _be(d, 0, d.length) / 10.0;
        break;
      case 0x1D:
        if (d.isNotEmpty) t.cruise = d[0] == 1;
        break;
      case 0x1F:
        if (d.isNotEmpty) {
          t.gearNo = d[0];
          t.gear = _gearName(d[0]);
        }
        break;
      case 0x22:
        t.driveMinutes = _be(d, 0, d.length);
        break;
      case 0x24:
        if (d.isNotEmpty) t.light = (d[0] & 0x0F) == 1;
        break;
      // Yeni donanım
      case 0x25:
        if (_w25 != null && !_w25!.isCompleted) _w25!.complete();
        t.lockRaw = '25: ${bytesToHex(d)}';
        if (d.length >= 2) {
          if (d[0] == 0 && d[1] == 0) t.locked = false;
          if (d[0] == 1 && d[1] == 1) t.locked = true;
        }
        break;
      case 0x27:
        if (d.isNotEmpty) t.light = (d[0] & 0x0F) == 1;
        break;
      case 0x29:
        if (d.length >= 2) {
          t.gearNo = d[1];
          t.gear = _gearName(d[1]);
        }
        break;
      case 0x30:
        if (d.length >= 10) {
          t.trip = _be(d, 2, 6) / 1000.0;
          t.total = _be(d, 6, 10) / 1000.0;
        }
        break;
      case 0x31:
        if (d.length >= 6) {
          t.battery = d[0].clamp(0, 100);
          t.temp = d[3];
          t.speed = _be(d, 4, 6) / 1000.0;
        }
        break;
    }
  }

  @override
  void dispose() {
    _loop?.cancel();
    _dataSub?.cancel();
    _connSub?.cancel();
    super.dispose();
  }
}
