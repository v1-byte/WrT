import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'logo_flight.dart';
import 'mood.dart';
import 'motion.dart';

class _P {
  double x, y, vx, vy, r;
  _P(this.x, this.y, this.vx, this.vy, this.r);
}

/// Animasi "rantai partikel" (particle network): titik-titik melayang dan
/// saling tersambung garis saat berdekatan. Sentuh/geser jari di atasnya:
/// titik tertarik ke jari dan tersambung ke jari seperti rantai.
///
/// Hemat baterai: berhenti saat app di latar belakang atau tab tidak aktif
/// (TickerMode), dan hanya menggambar satu bingkai diam bila pengguna
/// mematikan animasi di pengaturan aksesibilitas.
class ParticleNetwork extends StatefulWidget {
  final Color color;
  final Color? color2;

  /// Pengali jumlah titik (1 = bawaan).
  final double density;

  /// Jarak maksimum dua titik untuk tersambung (piksel logis).
  final double linkDistance;

  /// Pengali kecepatan gerak.
  final double speed;

  final bool interactive;

  /// Paket data berjalan di sepanjang garis (menandakan tautan sedang hidup).
  final bool flow;

  const ParticleNetwork({
    super.key,
    required this.color,
    this.color2,
    this.density = 1,
    this.linkDistance = 82,
    this.speed = 1,
    this.interactive = true,
    this.flow = false,
  });

  @override
  State<ParticleNetwork> createState() => _ParticleNetworkState();
}

class _ParticleNetworkState extends State<ParticleNetwork>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _rnd = math.Random(7);
  final _tick = ValueNotifier<int>(0);
  final List<_P> _ps = [];
  late final Ticker _ticker = createTicker(_onTick);
  Size _size = Size.zero;
  Offset? _touch;
  Duration _last = Duration.zero;
  double _clock = 0; // detik, untuk paket data
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final r = motionReduced(context);
    if (r != _reduced || !_ticker.isActive && !r) {
      _reduced = r;
      if (r) {
        _ticker.stop();
        _tick.value++; // satu bingkai diam
      } else if (!_ticker.isActive) {
        _last = Duration.zero;
        _ticker.start();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _ticker.muted = s != AppLifecycleState.resumed;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _tick.dispose();
    super.dispose();
  }

  void _seed(Size size) {
    _size = size;
    _ps.clear();
    if (size.isEmpty) return;
    final n = (size.width * size.height / 2600 * widget.density)
        .round()
        .clamp(18, 70);
    for (var i = 0; i < n; i++) {
      final a = _rnd.nextDouble() * math.pi * 2;
      final sp = (12 + _rnd.nextDouble() * 18) * widget.speed;
      _ps.add(_P(
        _rnd.nextDouble() * size.width,
        _rnd.nextDouble() * size.height,
        math.cos(a) * sp,
        math.sin(a) * sp,
        1.4 + _rnd.nextDouble() * 1.8,
      ));
    }
    _tick.value++;
  }

  void _onTick(Duration elapsed) {
    var dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt <= 0) return;
    dt = math.min(dt, 0.05);
    _clock += dt;
    final base = 20 * widget.speed;
    final maxSp = 90.0 * widget.speed;
    final t = _touch;
    for (final p in _ps) {
      if (t != null) {
        final dx = t.dx - p.x, dy = t.dy - p.y;
        final d = math.sqrt(dx * dx + dy * dy);
        if (d > 1 && d < 150) {
          final k = (1 - d / 150) * 140 * dt;
          p.vx += dx / d * k;
          p.vy += dy / d * k;
        }
      }
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      if (p.x < 0) {
        p.x = 0;
        p.vx = p.vx.abs();
      } else if (p.x > _size.width) {
        p.x = _size.width;
        p.vx = -p.vx.abs();
      }
      if (p.y < 0) {
        p.y = 0;
        p.vy = p.vy.abs();
      } else if (p.y > _size.height) {
        p.y = _size.height;
        p.vy = -p.vy.abs();
      }
      // Kecepatan pelan kembali ke laju dasar setelah ditarik jari.
      final sp = math.sqrt(p.vx * p.vx + p.vy * p.vy);
      if (sp > 0.01) {
        final target = sp > maxSp ? maxSp : (sp + (base - sp) * 0.6 * dt);
        final f = target / sp;
        p.vx *= f;
        p.vy *= f;
      }
    }
    _tick.value++;
  }

  void _touchAt(Offset? o) {
    _touch = o;
    if (_reduced) _tick.value++;
  }

  @override
  Widget build(BuildContext context) {
    Widget paint = RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, c) {
          final size = Size(
            c.maxWidth.isFinite ? c.maxWidth : 0,
            c.maxHeight.isFinite ? c.maxHeight : 0,
          );
          if (size != _size) {
            // Aman: hanya mengisi list; repaint lewat ValueNotifier.
            _seed(size);
          }
          return CustomPaint(
            size: size,
            painter: _NetPainter(
              ps: _ps,
              repaint: _tick,
              c1: widget.color,
              c2: widget.color2 ?? widget.color,
              linkD: widget.linkDistance,
              touch: () => _touch,
              flow: widget.flow,
              clock: () => _clock,
            ),
          );
        },
      ),
    );
    if (widget.interactive) {
      paint = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) => _touchAt(e.localPosition),
        onPointerMove: (e) => _touchAt(e.localPosition),
        onPointerUp: (_) => _touchAt(null),
        onPointerCancel: (_) => _touchAt(null),
        child: paint,
      );
    }
    return ExcludeSemantics(child: paint);
  }
}

class _NetPainter extends CustomPainter {
  final List<_P> ps;
  final Color c1, c2;
  final double linkD;
  final Offset? Function() touch;
  final bool flow;
  final double Function() clock;

  _NetPainter({
    required this.ps,
    required Listenable repaint,
    required this.c1,
    required this.c2,
    required this.linkD,
    required this.touch,
    this.flow = false,
    required this.clock,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    if (ps.isEmpty || size.isEmpty) return;
    final w = size.width;
    final line = Paint()
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    final dot = Paint();
    final packet = Paint();
    final linkD2 = linkD * linkD;

    for (var i = 0; i < ps.length; i++) {
      final a = ps[i];
      for (var j = i + 1; j < ps.length; j++) {
        final b = ps[j];
        final dx = a.x - b.x, dy = a.y - b.y;
        final d2 = dx * dx + dy * dy;
        if (d2 >= linkD2) continue;
        final t = 1 - math.sqrt(d2) / linkD;
        line.color = Color.lerp(c1, c2, ((a.x + b.x) / 2 / w).clamp(0.0, 1.0))!
            .withValues(alpha: 0.5 * t);
        canvas.drawLine(Offset(a.x, a.y), Offset(b.x, b.y), line);
        // Paket data: titik terang meluncur dari a ke b pada sebagian garis.
        if (flow && (i * 131 + j) % 3 == 0) {
          final k = (i * 131 + j) % 97 / 97;
          final ph = (clock() * 0.7 + k) % 1.0;
          packet.color = c2.withValues(alpha: 0.95 * t.clamp(0.25, 1.0));
          canvas.drawCircle(
            Offset(a.x + (b.x - a.x) * ph, a.y + (b.y - a.y) * ph),
            1.9,
            packet,
          );
        }
      }
    }

    final tp = touch();
    if (tp != null) {
      final reach = linkD * 1.6;
      line.strokeWidth = 1.4;
      for (final p in ps) {
        final dx = p.x - tp.dx, dy = p.y - tp.dy;
        final d = math.sqrt(dx * dx + dy * dy);
        if (d >= reach) continue;
        line.color = c2.withValues(alpha: 0.85 * (1 - d / reach));
        canvas.drawLine(Offset(p.x, p.y), tp, line);
      }
      canvas.drawCircle(
        tp,
        10,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = c2.withValues(alpha: 0.6),
      );
    }

    for (final p in ps) {
      dot.color = Color.lerp(c1, c2, (p.x / w).clamp(0.0, 1.0))!
          .withValues(alpha: 0.9);
      canvas.drawCircle(Offset(p.x, p.y), p.r, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _NetPainter old) =>
      old.c1 != c1 || old.c2 != c2 || old.linkD != linkD || old.flow != flow;
}

/// Banner mode (WRT Web / WRT Droid): latar gradien + rantai partikel
/// interaktif, dengan ikon yang berdenyut halus dan judul di atasnya.
class ParticleBanner extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;

  /// Warna dasar latar (container) dan aksen partikel/ikon.
  final Color background;
  final Color accent;
  final Color accent2;
  final Color foreground;

  /// Suasana dari status nyata: warna partikel (hijau aman, oranye peringatan,
  /// merah bocor) dan kecepatannya. Paket data mengalir saat [Mood.ok].
  final Mood mood;

  const ParticleBanner({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.background,
    required this.accent,
    required this.accent2,
    required this.foreground,
    this.mood = Mood.idle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tinted = mood.tint(accent);
    final tinted2 = mood == Mood.idle ? accent2 : mood.tint(accent2);
    return Reveal(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [background, Color.lerp(background, tinted2, 0.22)!],
            ),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: ParticleNetwork(
                  color: tinted,
                  color2: tinted2,
                  speed: mood.speed.clamp(1.0, 2.0).toDouble(),
                  flow: mood == Mood.ok,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    LogoFlightTarget(
                      child: PulseIcon(icon: icon, color: tinted),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: foreground,
                            ),
                          ),
                          Text(
                            body,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: foreground),
                          ),
                        ],
                      ),
                    ),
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

/// Ikon dengan cincin yang memuai pelan.
class PulseIcon extends StatefulWidget {
  final IconData icon;
  final Color color;
  const PulseIcon({super.key, required this.icon, required this.color});

  @override
  State<PulseIcon> createState() => _PulseIconState();
}

class _PulseIconState extends State<PulseIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 2));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (motionReduced(context)) {
      _c.stop();
      _c.value = 0;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 44,
      height: 44,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeOut.transform(_c.value);
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 28 + 16 * t,
                height: 28 + 16 * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: widget.color.withValues(alpha: 0.5 * (1 - t)),
                    width: 1.5,
                  ),
                ),
              ),
              Icon(widget.icon, color: widget.color),
            ],
          );
        },
      ),
    );
  }
}
