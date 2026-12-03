import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/native_bridge.dart';
import '../services/prefs_keys.dart';

/// Animasi pramuat "engine" WRT. Benar-benar menjalankan pemeriksaan awal
/// (prefs, jaringan, modul lokasi, overlay) sambil menampilkan boot sequence.
/// Peluncuran pertama = sequence penuh; peluncuran berikutnya lebih singkat.
/// Ketuk layar untuk melewati.
class SplashScreen extends StatefulWidget {
  final VoidCallback onFinished;
  const SplashScreen({super.key, required this.onFinished});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _BootStep {
  final String label;
  final Future<void> Function() run;
  const _BootStep(this.label, this.run);
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat();
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );
  late final AnimationController _credit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final AnimationController _out = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );

  final List<String> _log = [];
  int _done = 0;
  double _progress = 0;
  bool _skip = false;
  bool _firstRun = true;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _spin.dispose();
    _intro.dispose();
    _credit.dispose();
    _out.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      final mode = prefs.getString(PrefsKeys.splashMode) ?? 'auto';
      if (mode == 'off') {
        if (mounted) widget.onFinished();
        return;
      }
      _firstRun = switch (mode) {
        'full' => true,
        'short' => false,
        _ => !(prefs.getBool(PrefsKeys.splashSeen) ?? false),
      };
    } catch (_) {}
    if (!mounted) return;

    _intro.forward();
    await Future.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    _credit.forward();

    final steps = <_BootStep>[
      _BootStep('Menyalakan engine inti', () async {}),
      _BootStep('Memuat profil & fingerprint', () async {
        await SharedPreferences.getInstance();
      }),
      _BootStep('Memeriksa jaringan', () async {
        await NativeBridge.networkStatus();
      }),
      _BootStep('Menyiapkan modul lokasi', () async {
        await NativeBridge.mockLocationStatus();
      }),
      _BootStep('Menyiapkan overlay status', () async {
        await NativeBridge.canDrawOverlays();
      }),
      _BootStep('Engine siap', () async {}),
    ];

    final minStep = _firstRun ? 560 : 240;
    for (var i = 0; i < steps.length; i++) {
      final s = steps[i];
      final started = DateTime.now();
      if (!mounted) return;
      setState(() => _log.add(s.label));
      try {
        await s.run().timeout(const Duration(seconds: 2));
      } catch (_) {}
      final elapsed = DateTime.now().difference(started).inMilliseconds;
      final wait = _skip ? 0 : minStep - elapsed;
      if (wait > 0) await Future.delayed(Duration(milliseconds: wait));
      if (!mounted) return;
      setState(() {
        _done = i + 1;
        _progress = (i + 1) / steps.length;
      });
    }

    try {
      await prefs?.setBool(PrefsKeys.splashSeen, true);
    } catch (_) {}
    if (!_skip) await Future.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    await _out.forward();
    if (mounted) widget.onFinished();
  }

  @override
  Widget build(BuildContext context) {
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 11, height: 1.5);
    final visible = _log.length > 4 ? _log.sublist(_log.length - 4) : _log;
    final offset = _log.length - visible.length;

    return AnimatedBuilder(
      animation: _out,
      builder: (context, child) =>
          Opacity(opacity: 1 - _out.value, child: child),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _skip = true,
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0, -0.25),
                      radius: 0.9,
                      colors: [Color(0xFF1B1B1B), Colors.black],
                    ),
                  ),
                ),
              ),
              // Garis pindai tipis yang bergerak turun.
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _spin,
                  builder: (context, _) => Align(
                    alignment: Alignment(0, -1 + 2 * _spin.value),
                    child: Container(
                      height: 2,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.white.withOpacity(0),
                            Colors.white.withOpacity(0.07),
                            Colors.white.withOpacity(0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Column(
                  children: [
                    const Spacer(flex: 3),
                    SizedBox(
                      width: 270,
                      height: 270,
                      child: AnimatedBuilder(
                        animation: Listenable.merge([_spin, _intro]),
                        builder: (context, _) {
                          final t = Curves.easeOutCubic.transform(_intro.value);
                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              CustomPaint(
                                size: const Size(270, 270),
                                painter: _RingPainter(_spin.value, t),
                              ),
                              Opacity(
                                opacity: t,
                                child: Transform.scale(
                                  scale: 0.8 + 0.2 * t,
                                  child: ClipRect(
                                    clipper: _WipeClipper(t),
                                    child: Image.asset(
                                      'assets/wrt_logo.png',
                                      width: 168,
                                      filterQuality: FilterQuality.high,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 26),
                    SizedBox(
                      width: 270,
                      height: 86,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          for (var i = 0; i < visible.length; i++)
                            Text(
                              '${(offset + i) < _done ? '✓' : '›'} ${visible[i]}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: mono.copyWith(
                                color: (offset + i) < _done
                                    ? Colors.white38
                                    : Colors.white.withOpacity(0.85),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Spacer(flex: 2),
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: _progress),
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOut,
                      builder: (context, v, _) => Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: SizedBox(
                              width: 210,
                              height: 2,
                              child: LinearProgressIndicator(
                                value: v,
                                backgroundColor: Colors.white12,
                                valueColor: const AlwaysStoppedAnimation(
                                    Colors.white),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 36,
                            child: Text(
                              '${(v * 100).round()}%',
                              style: mono.copyWith(
                                  color: Colors.white54, fontSize: 10),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 34),
                    FadeTransition(
                      opacity: _credit,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.5),
                          end: Offset.zero,
                        ).animate(CurvedAnimation(
                            parent: _credit, curve: Curves.easeOutCubic)),
                        child: const Column(
                          children: [
                            Text(
                              'made by',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 11,
                                letterSpacing: 3,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'frostbyte. Tech',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double t; // 0..1 berulang
  final double reveal; // 0..1 saat intro
  _RingPainter(this.t, this.reveal);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.width / 2 - 6;
    final twoPi = math.pi * 2;

    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withOpacity(0.10 * reveal);
    canvas.drawCircle(center, r, base);
    canvas.drawCircle(center, r - 22, base);

    // Busur utama dengan ekor memudar.
    final rect = Rect.fromCircle(center: center, radius: r);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        colors: [
          Colors.white.withOpacity(0),
          Colors.white.withOpacity(0.95 * reveal),
          Colors.white.withOpacity(0),
        ],
        stops: const [0.0, 0.55, 1.0],
        transform: GradientRotation(t * twoPi),
      ).createShader(rect);
    canvas.drawArc(rect, t * twoPi, twoPi * 0.55, false, arc);

    // Tik berputar berlawanan arah.
    final head = -t * twoPi * 1.5;
    const count = 48;
    final tick = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < count; i++) {
      final a = i / count * twoPi;
      final d = (((a - head) % twoPi) + twoPi) % twoPi;
      final o = 1 - d / twoPi;
      tick.color = Colors.white.withOpacity((0.06 + 0.6 * o * o) * reveal);
      final p1 = center + Offset(math.cos(a), math.sin(a)) * (r - 34);
      final p2 = center + Offset(math.cos(a), math.sin(a)) * (r - 28);
      canvas.drawLine(p1, p2, tick);
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.t != t || old.reveal != reveal;
}

/// Membuka logo dari kiri ke kanan.
class _WipeClipper extends CustomClipper<Rect> {
  final double t;
  _WipeClipper(this.t);

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * t, size.height);

  @override
  bool shouldReclip(covariant _WipeClipper old) => old.t != t;
}
