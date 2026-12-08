import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:wifi_iot/wifi_iot.dart';
import 'package:wifi_scan/wifi_scan.dart';

// ====================================================================
// AYARLAR: ESP32 kodun farkliysa sadece bu bolumu degistir
// ====================================================================
const String kRobotIp = '192.168.4.1'; // ESP32 AP modundaki varsayilan IP
const String kRobotSsidPrefix = 'Cim_Robot'; // Robot agi bu ile baslar

class Api {
  static String get base => 'http://$kRobotIp';
  // Durum: JSON doner:
  // {"battery":87,"uptime":125,"esp32":true,"btsLeft":true,"btsRight":true,
  //  "btsBrush":true,"laserFront":false,"laserBack":false}
  static const status = '/status';
  // Motor: /motor?side=left|right|both&dir=fwd|back|stop&speed=max|mid|low
  static const motor = '/motor';
  // Stop / devam: /stop , /resume
  static const stop = '/stop';
  static const resume = '/resume';
  // Firca ve su: /brush?on=1 veya 0
  static const brush = '/brush';
}
// ====================================================================

const Color kBlue = Color(0xFF0B5FA5);
const Color kBg = Color(0xFF0E1621);
const Color kCard = Color(0xFF182433);

class Robot extends ChangeNotifier {
  bool connected = false;
  bool stopped = false;
  String speed = 'mid';
  int battery = 100;
  int uptime = 0;
  bool esp32 = false, btsLeft = false, btsRight = false, btsBrush = false;
  bool laserFront = false, laserBack = false;
  bool brushOn = false;
  Timer? _poll;
  Timer? _beep;

  void startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => refresh());
  }

  Future<void> refresh() async {
    try {
      final r = await http
          .get(Uri.parse('${Api.base}${Api.status}'))
          .timeout(const Duration(milliseconds: 900));
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      battery = (j['battery'] ?? battery) as int;
      uptime = (j['uptime'] ?? uptime) as int;
      esp32 = j['esp32'] == true;
      btsLeft = j['btsLeft'] == true;
      btsRight = j['btsRight'] == true;
      btsBrush = j['btsBrush'] == true;
      laserFront = j['laserFront'] == true;
      laserBack = j['laserBack'] == true;
    } catch (_) {
      esp32 = btsLeft = btsRight = btsBrush = false;
    }
    _updateBeep();
    notifyListeners();
  }

  void _updateBeep() {
    final alarm = laserFront || laserBack;
    if (alarm && _beep == null) {
      _beep = Timer.periodic(const Duration(milliseconds: 600), (_) {
        SystemSound.play(SystemSoundType.alert);
        HapticFeedback.heavyImpact();
      });
    } else if (!alarm) {
      _beep?.cancel();
      _beep = null;
    }
  }

  Future<void> _get(String path, [Map<String, String>? q]) async {
    try {
      await http
          .get(Uri.parse('${Api.base}$path').replace(queryParameters: q))
          .timeout(const Duration(milliseconds: 900));
    } catch (_) {}
  }

  void motor(String side, String dir) =>
      _get(Api.motor, {'side': side, 'dir': dir, 'speed': speed});

  void setSpeed(String s) {
    speed = s;
    notifyListeners();
  }

  void doStop() {
    stopped = true;
    _get(Api.stop);
    notifyListeners();
  }

  void doResume() {
    stopped = false;
    _get(Api.resume);
    notifyListeners();
  }

  void setBrush(bool on) {
    brushOn = on;
    _get(Api.brush, {'on': on ? '1' : '0'});
    notifyListeners();
  }

  String get uptimeText {
    final m = (uptime ~/ 60).toString().padLeft(2, '0');
    final s = (uptime % 60).toString().padLeft(2, '0');
    return '$m.$s';
  }
}

final robot = Robot();

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Cim Enerji',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark().copyWith(
          scaffoldBackgroundColor: kBg,
          colorScheme: const ColorScheme.dark(primary: kBlue),
        ),
        home: const Splash(),
      );
}

// ------------------------------------------------------------ GIRIS
class Splash extends StatefulWidget {
  const Splash({super.key});
  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> {
  @override
  void initState() {
    super.initState();
    Timer(const Duration(seconds: 2), () {
      if (mounted) {
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => const Home()));
      }
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.pets, size: 90, color: Colors.amber),
            SizedBox(height: 8),
            Text('ASLAN', style: TextStyle(fontSize: 22, letterSpacing: 6)),
            SizedBox(height: 24),
            Text('CİM ENERJİ',
                style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
          ]),
        ),
      );
}

// ------------------------------------------------------------ ANA EKRAN
class Home extends StatelessWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: robot,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            backgroundColor: kBlue,
            title: const Text('CİM ENERJİ'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const ConnectPage())),
                  child: const Text('Bağlan')),
              TextButton(
                  onPressed: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const ControlPage())),
                  child: const Text('Kontrol')),
            ],
          ),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            Row(children: [
              Expanded(
                  child: infoCard('Pil Seviyesi', '% ${robot.battery}',
                      color: robot.battery < 20 ? Colors.red : null)),
              const SizedBox(width: 10),
              Expanded(child: infoCard('Çalışma Süresi', robot.uptimeText)),
            ]),
            const SizedBox(height: 10),
            Card(
              color: kCard,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Robot Anlık Durum',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      statusRow('ESP32', robot.esp32),
                      statusRow('BTS Sol Motor', robot.btsLeft),
                      statusRow('BTS Sağ Motor', robot.btsRight),
                      statusRow('BTS Fırça Motor', robot.btsBrush),
                    ]),
              ),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: bigBtn('Fırça ve Su\nÇalıştır', Colors.green,
                      () => robot.setBrush(true))),
              const SizedBox(width: 10),
              Expanded(
                  child: bigBtn('Fırça ve Su\nDurdur', Colors.red,
                      () => robot.setBrush(false))),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: laserBox('Ön Lazer', robot.laserFront)),
              const SizedBox(width: 10),
              Expanded(child: laserBox('Arka Lazer', robot.laserBack)),
            ]),
          ]),
        ),
      );
}

Widget infoCard(String t, String v, {Color? color}) => Card(
      color: kCard,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 22),
        child: Column(children: [
          Text(t, style: const TextStyle(fontSize: 15)),
          const SizedBox(height: 6),
          Text(v,
              style: TextStyle(
                  fontSize: 26, fontWeight: FontWeight.bold, color: color)),
        ]),
      ),
    );

Widget statusRow(String name, bool ok) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Icon(ok ? Icons.check_circle : Icons.cancel,
            color: ok ? Colors.green : Colors.red, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(name)),
        Text(ok ? 'Çalışıyor' : 'Çalışmıyor',
            style: TextStyle(color: ok ? Colors.green : Colors.red)),
      ]),
    );

Widget bigBtn(String t, Color c, VoidCallback f) => SizedBox(
      height: 70,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
            backgroundColor: c, foregroundColor: Colors.white),
        onPressed: f,
        child: Text(t, textAlign: TextAlign.center),
      ),
    );

Widget laserBox(String t, bool on) => Container(
      height: 80,
      decoration: BoxDecoration(
        color: on ? Colors.red : kCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: on ? Colors.redAccent : Colors.white24),
      ),
      alignment: Alignment.center,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(t, style: const TextStyle(fontSize: 16)),
        Text(on ? 'ALGILANDI!' : 'Temiz',
            style: const TextStyle(fontWeight: FontWeight.bold)),
      ]),
    );

// ------------------------------------------------------------ BAGLAN
class ConnectPage extends StatefulWidget {
  const ConnectPage({super.key});
  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  List<WiFiAccessPoint> nets = [];
  bool scanning = false;
  String msg = '';

  @override
  void initState() {
    super.initState();
    scan();
  }

  Future<void> scan() async {
    setState(() {
      scanning = true;
      msg = '';
    });
    final p = await Permission.locationWhenInUse.request();
    if (!p.isGranted) {
      setState(() {
        scanning = false;
        msg = 'Wi-Fi taraması için konum izni gerekli.';
      });
      return;
    }
    await WiFiScan.instance.startScan();
    await Future.delayed(const Duration(seconds: 2));
    final r = await WiFiScan.instance.getScannedResults();
    final seen = <String>{};
    final list = r.where((e) => e.ssid.isNotEmpty && seen.add(e.ssid)).toList()
      ..sort((a, b) {
        final ra = a.ssid.startsWith(kRobotSsidPrefix) ? 0 : 1;
        final rb = b.ssid.startsWith(kRobotSsidPrefix) ? 0 : 1;
        if (ra != rb) return ra - rb;
        return b.level.compareTo(a.level);
      });
    if (!mounted) return;
    setState(() {
      nets = list;
      scanning = false;
      if (list.isEmpty) msg = 'Ağ bulunamadı. Konum ve Wi-Fi açık mı?';
    });
  }

  Future<void> connect(String ssid) async {
    final pass = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ssid),
        content: TextField(
            controller: pass,
            obscureText: true,
            decoration: const InputDecoration(
                labelText: 'Şifre (açık ağsa boş bırak)')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('İptal')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Bağlan')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => msg = '$ssid ağına bağlanılıyor...');
    final res = await WiFiForIoTPlugin.connect(
      ssid,
      password: pass.text,
      security:
          pass.text.isEmpty ? NetworkSecurity.NONE : NetworkSecurity.WPA,
      joinOnce: true,
      withInternet: false,
    );
    await WiFiForIoTPlugin.forceWifiUsage(true);
    robot.connected = res;
    if (res) robot.startPolling();
    if (!mounted) return;
    setState(() => msg = res ? 'Bağlandı: $ssid' : 'Bağlanılamadı.');
    if (res) {
      await Future.delayed(const Duration(milliseconds: 800));
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          backgroundColor: kBlue,
          title: const Text('Bağlan'),
          actions: [
            IconButton(onPressed: scan, icon: const Icon(Icons.refresh))
          ],
        ),
        body: Column(children: [
          if (scanning) const LinearProgressIndicator(),
          if (msg.isNotEmpty)
            Padding(padding: const EdgeInsets.all(10), child: Text(msg)),
          Expanded(
            child: ListView(
              children: nets.map((n) {
                final robotNet = n.ssid.startsWith(kRobotSsidPrefix);
                return ListTile(
                  leading: Icon(Icons.wifi,
                      color: robotNet ? Colors.amber : Colors.white70),
                  title: Text(n.ssid),
                  subtitle: Text('${n.level} dBm'),
                  trailing: robotNet ? const Icon(Icons.smart_toy) : null,
                  onTap: () => connect(n.ssid),
                );
              }).toList(),
            ),
          ),
        ]),
      );
}

// ------------------------------------------------------------ KONTROL
class ControlPage extends StatelessWidget {
  const ControlPage({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: robot,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
              backgroundColor: kBlue, title: const Text('Kontrol')),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            if (robot.laserFront || robot.laserBack)
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 10),
                color: Colors.red,
                child: Text(
                    'LAZER ALGILANDI: ${robot.laserFront ? "Ön " : ""}${robot.laserBack ? "Arka" : ""}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            Row(children: [
              Expanded(
                  child: bigBtn('STOP', Colors.red, robot.doStop)),
              const SizedBox(width: 10),
              Expanded(
                  child: bigBtn('DEVAM', Colors.green, robot.doResume)),
            ]),
            const SizedBox(height: 16),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: motorColumn('Sol Motor', 'left')),
              Container(width: 1, height: 160, color: Colors.white24),
              Expanded(child: motorColumn('Sağ Motor', 'right')),
            ]),
            const SizedBox(height: 16),
            const Center(child: Text('Ortak Buton')),
            const SizedBox(height: 6),
            holdBtn('İLERİ', Icons.keyboard_arrow_up, 'both', 'fwd'),
            const SizedBox(height: 6),
            holdBtn('GERİ', Icons.keyboard_arrow_down, 'both', 'back'),
            const SizedBox(height: 16),
            Row(children: [
              speedBtn('Hız Max', 'max'),
              speedBtn('Hız Orta', 'mid'),
              speedBtn('Hız Düşük', 'low'),
            ]),
          ]),
        ),
      );

  Widget motorColumn(String t, String side) => Column(children: [
        Text(t, style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 6),
        SizedBox(
            width: 110,
            child: holdBtn('İLERİ', Icons.keyboard_arrow_up, side, 'fwd')),
        const SizedBox(height: 6),
        SizedBox(
            width: 110,
            child: holdBtn('GERİ', Icons.keyboard_arrow_down, side, 'back')),
      ]);

  // Basili tuttukca hareket eder, birakinca o motor durur
  Widget holdBtn(String t, IconData i, String side, String dir) => Listener(
        onPointerDown: (_) {
          if (!robot.stopped) robot.motor(side, dir);
        },
        onPointerUp: (_) => robot.motor(side, 'stop'),
        onPointerCancel: (_) => robot.motor(side, 'stop'),
        child: Container(
          height: 54,
          decoration: BoxDecoration(
              color: kCard,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white38)),
          alignment: Alignment.center,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(i),
            const SizedBox(width: 4),
            Text(t),
          ]),
        ),
      );

  Widget speedBtn(String t, String v) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: robot.speed == v ? kBlue : kCard,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            onPressed: () => robot.setSpeed(v),
            child: Text(t),
          ),
        ),
      );
}
