import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'controller.dart';
import 'protocol.dart';

const ink = Color(0xFF14222B);
const paper = Color(0xFFE9EDEF);
const signal = Color(0xFFE4572E);

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Onvo Kontrol',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: paper,
        colorScheme: ColorScheme.fromSeed(
          seedColor: signal,
          brightness: Brightness.light,
          primary: ink,
          secondary: signal,
          surface: paper,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: paper,
          foregroundColor: ink,
          elevation: 0,
        ),
      ),
      home: const ScanPage(),
    );
  }
}

String nameOf(ScanResult r) {
  final adv = r.advertisementData.advName;
  return adv.isNotEmpty ? adv : r.device.platformName;
}

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  List<ScanResult> results = [];
  bool scanning = false;
  StreamSubscription? _s1;
  StreamSubscription? _s2;

  @override
  void initState() {
    super.initState();
    _s1 = FlutterBluePlus.scanResults.listen((r) {
      if (mounted) setState(() => results = r);
    });
    _s2 = FlutterBluePlus.isScanning.listen((s) {
      if (mounted) setState(() => scanning = s);
    });
  }

  @override
  void dispose() {
    _s1?.cancel();
    _s2?.cancel();
    super.dispose();
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _scan() async {
    await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();
    final state = await FlutterBluePlus.adapterState.first;
    if (state != BluetoothAdapterState.on) {
      _msg('Bluetooth kapalı. Açıp tekrar deneyin.');
      return;
    }
    await FlutterBluePlus.startScan(timeout: const Duration(seconds: 8));
  }

  @override
  Widget build(BuildContext context) {
    final list = results.where((r) => nameOf(r).isNotEmpty).toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));
    return Scaffold(
      appBar: AppBar(title: const Text('Scooter bul')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: scanning ? null : _scan,
                child: Text(scanning ? 'Aranıyor...' : 'Cihazları ara'),
              ),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Scooter\'ı açın, resmi uygulamanın bağlı olmadığından emin olun ve cihazları arayın.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final r = list[i];
                      final n = nameOf(r);
                      final likely = n.toLowerCase().contains('road gear');
                      return ListTile(
                        leading: Icon(
                          Icons.electric_scooter,
                          color: likely ? signal : ink,
                        ),
                        title: Text(n),
                        subtitle: Text(
                          '${r.device.remoteId}   sinyal ${r.rssi}',
                        ),
                        trailing: likely ? const Text('Muhtemel scooter') : null,
                        onTap: () async {
                          await FlutterBluePlus.stopScan();
                          if (!context.mounted) return;
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => DashboardPage(device: r.device),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class DashboardPage extends StatefulWidget {
  final BluetoothDevice device;
  const DashboardPage({super.key, required this.device});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final ctrl = ScooterController();
  final rawCtrl = TextEditingController();
  final pinCtrl = TextEditingController(text: '0000');
  final newPinCtrl = TextEditingController();
  final newPin2Ctrl = TextEditingController();
  bool ambientNew = true;
  int _fx = 0;
  bool autoChecksum = true;

  @override
  void initState() {
    super.initState();
    ctrl.connect(widget.device);
  }

  @override
  void dispose() {
    ctrl.disconnect();
    ctrl.dispose();
    rawCtrl.dispose();
    pinCtrl.dispose();
    newPinCtrl.dispose();
    newPin2Ctrl.dispose();
    super.dispose();
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  bool _stopped() {
    if (ctrl.t.speed > 2) {
      _msg('Önce durun. Hareket halindeyken bu ayar değiştirilmez.');
      return false;
    }
    return true;
  }

  String _time(int minutes) {
    final h = (minutes ~/ 60).toString().padLeft(2, '0');
    final m = (minutes % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
        final t = ctrl.t;
        return Scaffold(
          appBar: AppBar(
            title: Text(ctrl.status),
            actions: [
              IconButton(
                icon: Icon(
                  ctrl.connected
                      ? Icons.bluetooth_connected
                      : Icons.bluetooth_disabled,
                ),
                onPressed: ctrl.connected
                    ? null
                    : () => ctrl.connect(widget.device),
                tooltip: 'Yeniden bağlan',
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            children: [
              _speed(t),
              const SizedBox(height: 20),
              _battery(t),
              const SizedBox(height: 20),
              _stats(t),
              const SizedBox(height: 28),
              const Text('Sürüş kademesi',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              _levels(t),
              const SizedBox(height: 24),
              _controls(t),
              const SizedBox(height: 8),
              ExpansionTile(
                title: const Text('Kilit şifresi'),
                subtitle: const Text('Şifreyi değiştir'),
                children: [_pinChange()],
              ),
              ExpansionTile(
                title: const Text('Ambiyans ışığı'),
                subtitle: const Text('Renk ve efekt'),
                children: [_ambient()],
              ),
              ExpansionTile(
                title: const Text('Araç ayarları'),
                subtitle:
                    const Text('Hız sabitleme, başlatma modu, birim, öz test'),
                children: [_settings(t)],
              ),
              ExpansionTile(
                title: const Text('Teşhis'),
                subtitle: const Text('Ham komut gönder, trafiği izle'),
                children: [_diagnostics()],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _speed(Telemetry t) {
    return Column(
      children: [
        const SizedBox(height: 8),
        Text(
          t.speed.round().toString(),
          style: const TextStyle(
            fontSize: 132,
            fontWeight: FontWeight.w800,
            height: 1,
            color: ink,
          ),
        ),
        Text(t.unit == 2 ? 'mil/sa' : 'km/sa',
            style: const TextStyle(fontSize: 18, color: ink)),
      ],
    );
  }

  Widget _battery(Telemetry t) {
    final b = t.battery;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Batarya'),
            Text(b == null ? '-' : '%$b',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: b == null ? 0 : b / 100,
          minHeight: 10,
          color: (b ?? 100) < 20 ? signal : ink,
          backgroundColor: const Color(0xFFCBD3D8),
        ),
      ],
    );
  }

  Widget _stat(String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 2),
          Text(value,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _stats(Telemetry t) {
    final u = t.unit == 2 ? 'mil' : 'km';
    final lock = t.locked == null ? '-' : (t.locked! ? 'Kilitli' : 'Açık');
    return Column(
      children: [
        Row(children: [
          _stat('Bu yolculuk', '${t.trip.toStringAsFixed(1)} $u'),
          _stat('Toplam', '${t.total.toStringAsFixed(1)} $u'),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          _stat('Sürüş süresi', _time(t.driveMinutes)),
          _stat('Sıcaklık', t.temp == null ? '-' : '${t.temp} °C'),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          _stat('Kademe', t.gear),
          _stat('Kilit', lock),
        ]),
      ],
    );
  }

  Widget _levels(Telemetry t) {
    const keys = ['Eco', 'D', 'S'];
    final sel = (t.gearNo >= 2 && t.gearNo <= 4) ? keys[t.gearNo - 2] : null;
    return SegmentedButton<String>(
      emptySelectionAllowed: true,
      showSelectedIcon: false,
      segments: keys
          .map((k) => ButtonSegment<String>(value: k, label: Text(k)))
          .toList(),
      selected: sel == null ? <String>{} : {sel},
      onSelectionChanged: ctrl.connected
          ? (s) {
              if (s.isEmpty || !_stopped()) return;
              ctrl.sendHex(Cmd.levels[s.first]!);
            }
          : null,
    );
  }

  void _unlockWithPin() {
    final pin = pinCtrl.text;
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      _msg('Şifre 4 haneli olmalı.');
      return;
    }
    if (ctrl.pinAttempts >= 3) {
      _msg('3 deneme yapıldı. Daha fazla denemek scooter\'ı geçici kilitleyebilir.');
      return;
    }
    ctrl.pinAttempts++;
    ctrl.sendBytes(unlockPinFrame(pin));
  }

  Future<void> _changePin() async {
    final a = newPinCtrl.text;
    final b = newPin2Ctrl.text;
    if (!RegExp(r'^\d{4}$').hasMatch(a)) {
      _msg('Yeni şifre 4 haneli rakam olmalı.');
      return;
    }
    if (a != b) {
      _msg('Şifreler aynı değil.');
      return;
    }
    if (ctrl.t.locked != false) {
      _msg('Şifreyi değiştirmek için scooter açık (kilitsiz) olmalı.');
      return;
    }
    if (!_stopped()) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Şifre değiştirilsin mi?'),
        content: Text(
            'Scooter yeni şifre ($a) ile KİLİTLENECEK. Açmak için bu şifreyi girmen gerekecek. Şifreyi bir yere not et, unutursan kilidi açamayabilirsin.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Vazgeç')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Değiştir ve kilitle')),
        ],
      ),
    );
    if (ok != true) return;
    final result = await ctrl.lockWithNewPin(a);
    if (!mounted) return;
    pinCtrl.text = a;
    newPinCtrl.clear();
    newPin2Ctrl.clear();
    _msg(result);
  }

  List<int> _ambientFrame(int mode, {int r = 0, int g = 0, int b = 0, int fx = 0}) {
    final front = (ctrl.t.light ?? false) ? 1 : 0;
    return withChecksum(
        [0xFF, 0x55, 0x27, 0x06, front, mode, r, g, b, fx]);
  }

  Widget _ambient() {
    final on = ctrl.connected;
    const colors = <String, List<int>>{
      'Kapat': [0, 0, 0],
      'Beyaz': [255, 255, 255],
      'Kırmızı': [255, 0, 0],
      'Yeşil': [0, 255, 0],
      'Mavi': [0, 0, 255],
      'Mor': [160, 32, 240],
      'Sarı': [255, 200, 0],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Bir renk seç. "Kapat" siyah renk gönderir, ışığı söndürmesi beklenir. Efekt moduna dönmek için "Efekti değiştir"e bas.',
          style: TextStyle(fontSize: 13),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Yeni paket biçimi'),
          subtitle: const Text('Çalışmazsa kapatıp eski biçimi dene'),
          value: ambientNew,
          onChanged: (v) => setState(() => ambientNew = v),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: colors.entries
              .map((e) => ActionChip(
                    avatar: CircleAvatar(
                      radius: 10,
                      backgroundColor: Color.fromARGB(
                          255, e.value[0], e.value[1], e.value[2]),
                    ),
                    label: Text(e.key),
                    onPressed: on
                        ? () => ctrl.sendBytes(ambientNew
                            ? _ambientFrame(0,
                                r: e.value[0], g: e.value[1], b: e.value[2])
                            : withChecksum(
                                [0xFF, 0x55, 0x15, 0x03, ...e.value]))
                        : null,
                  ))
              .toList(),
        ),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: on
              ? () {
                  if (ambientNew) {
                    _fx = (_fx + 1) % 8;
                    ctrl.sendBytes(_ambientFrame(1, fx: _fx));
                  } else {
                    ctrl.sendHex(Cmd.ambientEffect);
                  }
                }
              : null,
          child: const Text('Efekti değiştir'),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _pinChange() {
    final on = ctrl.connected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Yeni şifre scooter\'a kilitlenirken yazılır. İşlem sonunda scooter kilitli kalır, yeni şifreyle açarsın.',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: newPinCtrl,
          keyboardType: TextInputType.number,
          maxLength: 4,
          decoration: const InputDecoration(
            labelText: 'Yeni şifre',
            counterText: '',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: newPin2Ctrl,
          keyboardType: TextInputType.number,
          maxLength: 4,
          decoration: const InputDecoration(
            labelText: 'Yeni şifre (tekrar)',
            counterText: '',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: on ? _changePin : null,
          child: const Text('Değiştir ve kilitle'),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _controls(Telemetry t) {
    final on = ctrl.connected;
    return Column(
      children: [
        Row(children: [
          Expanded(
            child: FilledButton.tonal(
              onPressed: on ? () => ctrl.sendHex(Cmd.lightOn) : null,
              child: const Text('Far aç'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton.tonal(
              onPressed: on ? () => ctrl.sendHex(Cmd.lightOff) : null,
              child: const Text('Far kapat'),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton(
              onPressed: on ? () => ctrl.sendHex(Cmd.lock) : null,
              child: const Text('Kilitle'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: OutlinedButton(
              onPressed: on ? _unlockWithPin : null,
              child: const Text('Kilidi aç'),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          SizedBox(
            width: 100,
            child: TextField(
              controller: pinCtrl,
              keyboardType: TextInputType.number,
              maxLength: 4,
              decoration: const InputDecoration(
                labelText: 'Şifre',
                counterText: '',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Kilidi açmak için 4 haneli şifreyi girip "Kilidi aç"a basın.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ]),
      ],
    );
  }

  Widget _settings(Telemetry t) {
    final on = ctrl.connected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          _stat('Akü voltajı', t.voltage == null ? '-' : '${t.voltage} V'),
          _stat('Jant çapı',
              t.wheelInch == null ? '-' : '${t.wheelInch!.toStringAsFixed(1)} inç'),
        ]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Hız sabitleme'),
          value: t.cruise ?? false,
          onChanged: on
              ? (v) => ctrl.sendHex(v ? Cmd.cruiseOn : Cmd.cruiseOff)
              : null,
        ),
        const Text('Başlatma modu'),
        const SizedBox(height: 6),
        SegmentedButton<int>(
          emptySelectionAllowed: true,
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 1, label: Text('Sıfırdan')),
            ButtonSegment(value: 2, label: Text('İtmeli')),
          ],
          selected: t.bootMode == null ? <int>{} : {t.bootMode!},
          onSelectionChanged: on
              ? (s) {
                  if (s.isEmpty || !_stopped()) return;
                  ctrl.sendHex(s.first == 1 ? Cmd.bootZero : Cmd.bootPush);
                }
              : null,
        ),
        const SizedBox(height: 16),
        const Text('Hız birimi'),
        const SizedBox(height: 6),
        SegmentedButton<int>(
          emptySelectionAllowed: true,
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 1, label: Text('km/sa')),
            ButtonSegment(value: 2, label: Text('mil/sa')),
          ],
          selected: t.unit == null ? <int>{} : {t.unit!},
          onSelectionChanged: on
              ? (s) {
                  if (s.isEmpty) return;
                  ctrl.sendHex(s.first == 1 ? Cmd.unitKm : Cmd.unitMile);
                }
              : null,
        ),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: on ? _confirmSelfTest : null,
          child: const Text('Araç öz testi'),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Future<void> _confirmSelfTest() async {
    if (!_stopped()) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Öz test başlatılsın mı?'),
        content: const Text(
            'Scooter durmalı ve tekerleğin etrafı boş olmalı.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Vazgeç')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Başlat')),
        ],
      ),
    );
    if (ok == true) ctrl.sendHex(Cmd.selfTest);
  }

  Widget _diagnostics() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: rawCtrl,
          decoration: const InputDecoration(
            labelText: 'Hex komut',
            hintText: 'FF 55 17 01 02',
            border: OutlineInputBorder(),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Checksum\'ı otomatik ekle'),
          subtitle: const Text('Açıkken son bayt yazılmaz'),
          value: autoChecksum,
          onChanged: (v) => setState(() => autoChecksum = v),
        ),
        FilledButton(
          onPressed: ctrl.connected
              ? () {
                  var b = hexToBytes(rawCtrl.text);
                  if (b.isEmpty) return;
                  if (autoChecksum) b = withChecksum(b);
                  ctrl.sendBytes(b);
                }
              : null,
          child: const Text('Gönder'),
        ),
        const SizedBox(height: 12),
        Text('Son gönderilen: ${ctrl.lastSent}',
            style: const TextStyle(fontSize: 12)),
        Text('Son kilit cevabı: ${ctrl.t.lockRaw}',
            style: const TextStyle(fontSize: 12)),
        const SizedBox(height: 8),
        Container(
          height: 240,
          width: double.infinity,
          padding: const EdgeInsets.all(8),
          color: ink,
          child: SingleChildScrollView(
            reverse: true,
            child: SelectableText(
              ctrl.log.isEmpty ? 'Henüz trafik yok' : ctrl.log.join('\n'),
              style: const TextStyle(
                color: Colors.white,
                fontFamily: 'monospace',
                fontSize: 12,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
