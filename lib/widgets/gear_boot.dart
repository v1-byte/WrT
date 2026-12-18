import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'mood.dart';
import 'motion.dart';

/// Banner WRT Droid: tiga roda gigi yang saling mengunci berputar, cincin tanda
/// menit yang berputar berlawanan, serta log boot yang terus mengetik. Gaya
/// mengikuti animasi boot Android. Menghormati "Hapus animasi".
class GearBootBanner extends StatefulWidget {
  final String title;
  final String body;
  final Color background;
  final Color accent;
  final Color accent2;
  final Color foreground;
  final List<String> bootLines;

  /// Suasana dari status nyata: roda gigi berputar pelan saat [Mood.idle],
  /// cepat saat [Mood.active], dan tersendat merah saat [Mood.error].
  final Mood mood;

  /// Teks galat singkat; ditampilkan menggantikan log boot saat [Mood.error].
  final String? errorLine;

  const GearBootBanner({
    super.key,
    required this.title,
    required this.body,
    required this.background,
    required this.accent,
    required this.accent2,
    required this.foreground,
    this.mood = Mood.idle,
    this.errorLine,
    this.bootLines = const [
      'Menyalakan modul Droid',
      'Memuat daftar aplikasi',
      'Menyiapkan overlay',
      'Menyinkronkan profil',
      'Droid siap',
    ],
  });

  @override
  State<GearBootBanner> createState() => _GearBootBannerState();
}

class _GearBootBannerState extends State<GearBootBanner>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  /// Detik per putaran penuh pada laju siaga.
  static const _period = 10.0;

  late final Ticker _ticker = createTicker(_onTick);
  final ValueNotifier<double> _turn = ValueNotifier<double>(0.2);
  late final AnimationController _boot = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );

  Duration _last = Duration.zero;
  double _speed = 1; // dihaluskan menuju target agar tidak melompat
  double _clock = 0; // detik, untuk gerak tersendat saat galat
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _speed = widget.mood.speed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final r = motionReduced(context);
    if (r) {
      _reduced = true;
      if (_ticker.isActive) _ticker.stop();
      _boot.stop();
      _turn.value = 0.2;
      _boot.value = 1;
    } else {
      _reduced = false;
      if (!_ticker.isActive) {
        _last = Duration.zero;
        _ticker.start();
      }
      if (!_boot.isAnimating) _boot.repeat();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _ticker.muted = s != AppLifecycleState.resumed;
  }

  void _onTick(Duration elapsed) {
    var dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt <= 0) return;
    dt = math.min(dt, 0.05);
    _clock += dt;
    _speed += (widget.mood.speed - _speed) * math.min(1.0, dt * 3);
    final gate = widget.mood == Mood.error ? gearStutter(_clock) : 1.0;
    _turn.value = (_turn.value + dt / _period * _speed * gate) % 1.0;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _turn.dispose();
    _boot.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mood = widget.mood;
    final showError = mood == Mood.error && widget.errorLine != null;
    final ink = widget.foreground;
    return Reveal(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: mood.tint(widget.accent)),
          duration: Duration(milliseconds: _reduced ? 0 : 450),
          builder: (context, tinted, _) {
            final accent = tinted ?? widget.accent;
            return DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    widget.background,
                    Color.lerp(widget.background, widget.accent2, 0.22)!,
                  ],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    SizedBox(
                      width: 128,
                      height: 128,
                      child: Stack(
                        children: [
                          RepaintBoundary(
                            child: ValueListenableBuilder<double>(
                              valueListenable: _turn,
                              builder: (context, turn, _) => CustomPaint(
                                size: const Size(128, 128),
                                painter: _GearClusterPainter(
                                  turn: turn,
                                  accent: accent,
                                  accent2: mood == Mood.error
                                      ? accent
                                      : widget.accent2,
                                  ink: ink,
                                ),
                              ),
                            ),
                          ),
                          // Ikon Android di dalam lubang roda gigi utama (pusat 46,66).
                          Positioned(
                            left: 46 - 14,
                            top: 66 - 14,
                            width: 28,
                            height: 28,
                            child: Icon(
                              Icons.android,
                              size: 28,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.body,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: ink),
                          ),
                          const SizedBox(height: 8),
                          if (showError)
                            _ErrorLine(text: widget.errorLine!, color: accent)
                          else
                            AnimatedBuilder(
                              animation: _boot,
                              builder: (context, _) => _BootLog(
                                lines: widget.bootLines,
                                progress: _boot.value,
                                accent: accent,
                                ink: ink,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Faktor laju (0..1) untuk gerak tersendat: berputar sebentar, lalu macet.
/// Murni dan deterministik supaya bisa dites.
double gearStutter(double seconds) {
  const cycle = 1.2;
  final phase = (seconds % cycle) / cycle;
  return phase < 0.18 ? 1.0 : 0.04;
}

/// Satu baris galat merah menggantikan log boot.
class _ErrorLine extends StatelessWidget {
  final String text;
  final Color color;
  const _ErrorLine({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '✗ $text',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: 1,
            minHeight: 4,
            color: color,
            backgroundColor: color.withValues(alpha: 0.18),
          ),
        ),
      ],
    );
  }
}

/// Dua baris log terakhir: baris sebelumnya memudar, baris aktif mengetik.
class _BootLog extends StatelessWidget {
  final List<String> lines;
  final double progress;
  final Color accent;
  final Color ink;

  const _BootLog({
    required this.lines,
    required this.progress,
    required this.accent,
    required this.ink,
  });

  @override
  Widget build(BuildContext context) {
    final n = lines.length;
    final pos = (progress * n).clamp(0.0, n - 0.0001).toDouble();
    final idx = pos.floor();
    final frac = pos - idx;
    final current = lines[idx];
    final typed = current.substring(
      0,
      math.max(1, (current.length * math.min(1.0, frac * 1.6)).ceil()),
    );
    final prev = idx > 0 ? lines[idx - 1] : null;
    final style = TextStyle(
      fontFamily: 'monospace',
      fontSize: 11,
      color: ink,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 14,
          child: Text(
            prev == null ? '' : '✓ $prev',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(color: ink.withValues(alpha: 0.55)),
          ),
        ),
        Text(
          '› ${typed}_',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style.copyWith(color: accent, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 4,
            color: accent,
            backgroundColor: accent.withValues(alpha: 0.18),
          ),
        ),
      ],
    );
  }
}

/// Menggambar tiga roda gigi yang saling mengunci, cincin tanda, dan titik pusat.
/// Koordinat dihitung dalam ruang 128x128 lalu diskalakan ke ukuran kotak.
class _GearClusterPainter extends CustomPainter {
  final double turn; // 0..1 per putaran penuh
  final Color accent;
  final Color accent2;
  final Color ink;

  const _GearClusterPainter({
    required this.turn,
    required this.accent,
    required this.accent2,
    required this.ink,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 128;
    canvas.save();
    canvas.scale(s);
    final a = 2 * math.pi * turn;

    // Cincin tanda berputar berlawanan arah.
    const ringCtr = Offset(64, 64);
    canvas.drawCircle(
      ringCtr,
      62,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = ink.withValues(alpha: 0.25),
    );
    final tick = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 24; i++) {
      final ang = -a * 0.5 + i * 2 * math.pi / 24;
      final dir = Offset(math.cos(ang), math.sin(ang));
      tick.color = (i % 6 == 0 ? accent2 : ink).withValues(
        alpha: i % 6 == 0 ? 0.95 : 0.45,
      );
      canvas.drawLine(ringCtr + dir * 56, ringCtr + dir * 62, tick);
    }

    // Tiga roda gigi. Arah berselang-seling; roda kecil berputar lebih cepat.
    const teethA = 11;
    const teethB = 8;
    const teethC = 7;
    const ctrA = Offset(46, 66);
    const ctrB = Offset(98, 44);
    const ctrC = Offset(83, 91);
    final angA = a;
    final angB = -a * teethA / teethB + math.pi / teethB;
    final angC = a * teethA / teethC;

    _gear(canvas, ctrA, 34, teethA, angA, accent, 17);
    _gear(canvas, ctrB, 22, teethB, angB, accent2, 6);
    _gear(canvas, ctrC, 15, teethC, angC, ink.withValues(alpha: 0.85), 4);

    // Titik sumbu.
    final dot = Paint()..color = ink;
    canvas.drawCircle(ctrB, 1.6, dot);
    canvas.drawCircle(ctrC, 1.4, dot);

    canvas.restore();
  }

  void _gear(
    Canvas canvas,
    Offset ctr,
    double outer,
    int teeth,
    double angle,
    Color color,
    double hole,
  ) {
    final root = outer * 0.8;
    final step = 2 * math.pi / teeth;
    final path = Path();
    for (var i = 0; i < teeth; i++) {
      final base = i * step;
      final pts = <Offset>[
        _at(ctr, root, angle + base),
        _at(ctr, outer, angle + base + 0.12 * step),
        _at(ctr, outer, angle + base + 0.38 * step),
        _at(ctr, root, angle + base + 0.5 * step),
      ];
      if (i == 0) path.moveTo(pts[0].dx, pts[0].dy);
      for (final p in pts) {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    // Lubang tengah dibuat dengan evenodd agar tembus.
    path.addOval(Rect.fromCircle(center: ctr, radius: hole));
    path.fillType = PathFillType.evenOdd;

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.fill
        ..color = color
        ..isAntiAlias = true,
    );
  }

  Offset _at(Offset ctr, double r, double t) =>
      ctr + Offset(math.cos(t), math.sin(t)) * r;

  @override
  bool shouldRepaint(covariant _GearClusterPainter old) =>
      old.turn != turn ||
      old.accent != accent ||
      old.accent2 != accent2 ||
      old.ink != ink;
}
