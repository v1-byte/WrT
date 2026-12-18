import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'motion.dart' show motionReduced;

/// Latar aurora: beberapa bola cahaya lembut yang melayang pelan dan saling
/// bertumpuk. Patuh pada "Hapus animasi" (diam di satu posisi), tidak
/// menerima sentuhan, dan digambar di layer sendiri (`RepaintBoundary`).
class AuroraBackdrop extends StatefulWidget {
  final List<Color> colors;

  /// Kekuatan cahaya 0..1 (alpha di pusat bola).
  final double intensity;

  const AuroraBackdrop({
    super.key,
    required this.colors,
    this.intensity = 0.24,
  });

  @override
  State<AuroraBackdrop> createState() => _AuroraBackdropState();
}

class _AuroraBackdropState extends State<AuroraBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 16),
  )..repeat();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (motionReduced(context)) {
      _c.stop();
      _c.value = 0.25;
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
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _AuroraPainter(_c, widget.colors, widget.intensity),
        ),
      ),
    );
  }
}

class _AuroraPainter extends CustomPainter {
  final Animation<double> t;
  final List<Color> colors;
  final double intensity;

  _AuroraPainter(this.t, this.colors, this.intensity) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    if (colors.isEmpty || size.isEmpty) return;
    final twoPi = math.pi * 2;
    final base = math.min(size.width, size.height);
    for (var i = 0; i < colors.length; i++) {
      // Tiap bola punya fase dan laju sedikit berbeda supaya gerak tidak
      // terlihat berulang secara serempak.
      final phase = i / colors.length * twoPi;
      final a = t.value * twoPi * (i.isEven ? 1 : -1) + phase;
      final cx = size.width * (0.5 + 0.34 * math.cos(a));
      final cy = size.height * (0.38 + 0.26 * math.sin(a * 0.8 + phase));
      final radius = base * (0.62 + 0.12 * math.sin(a * 1.3));
      final rect = Rect.fromCircle(center: Offset(cx, cy), radius: radius);
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            colors[i].withValues(alpha: intensity),
            colors[i].withValues(alpha: 0),
          ],
        ).createShader(rect);
      canvas.drawCircle(rect.center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _AuroraPainter old) =>
      old.colors != colors || old.intensity != intensity;
}

/// Sapuan kilau diagonal yang melintas di atas [child] sesekali. Hanya
/// menyentuh piksel yang sudah ada di [child] (BlendMode.srcATop), jadi
/// bentuk logo atau tombol tidak berubah.
class ShineSweep extends StatefulWidget {
  final Widget child;

  /// Waktu satu siklus (sapuan + jeda).
  final Duration period;

  /// Jeda sebelum sapuan pertama.
  final Duration delay;
  final bool active;
  final double strength;

  const ShineSweep({
    super.key,
    required this.child,
    this.period = const Duration(milliseconds: 3600),
    this.delay = Duration.zero,
    this.active = true,
    this.strength = 0.5,
  });

  @override
  State<ShineSweep> createState() => _ShineSweepState();
}

class _ShineSweepState extends State<ShineSweep>
    with SingleTickerProviderStateMixin {
  // Bagian awal siklus yang dipakai menyapu; sisanya diam.
  static const _sweepPart = 0.32;

  late final AnimationController _c =
      AnimationController(vsync: this, duration: widget.period);
  bool _started = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _c.value = 1; // diam (kilau tidak terlihat) sampai jeda awal lewat
  }

  void _sync() {
    final run = widget.active && !motionReduced(context);
    if (run && !_started) {
      _started = true;
      Future<void>.delayed(widget.delay, () {
        if (_disposed || !mounted) return;
        if (widget.active && !motionReduced(context)) _c.repeat();
      });
    } else if (!run) {
      _started = false;
      _c.stop();
      _c.value = 1; // posisi diam: kilau tidak terlihat
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant ShineSweep old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _sync();
  }

  @override
  void dispose() {
    _disposed = true;
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (motionReduced(context)) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final p = (_c.value / _sweepPart).clamp(0.0, 1.0);
        final idle = !widget.active || _c.value >= _sweepPart;
        final pos = -0.3 + 1.6 * Curves.easeInOut.transform(p);
        final a = idle ? 0.0 : widget.strength;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            begin: const Alignment(-1, -0.5),
            end: const Alignment(1, 0.5),
            colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: a),
              Colors.white.withValues(alpha: 0),
            ],
            stops: [
              (pos - 0.16).clamp(0.0, 1.0),
              pos.clamp(0.0, 1.0),
              (pos + 0.16).clamp(0.0, 1.0),
            ],
          ).createShader(rect),
          child: child,
        );
      },
    );
  }
}

/// Membesar-mengecil pelan (napas). Cocok untuk ikon peringatan atau titik
/// perhatian. Diam total bila animasi dimatikan.
class Breathing extends StatefulWidget {
  final Widget child;
  final double amount;
  final Duration period;

  const Breathing({
    super.key,
    required this.child,
    this.amount = 0.08,
    this.period = const Duration(milliseconds: 1800),
  });

  @override
  State<Breathing> createState() => _BreathingState();
}

class _BreathingState extends State<Breathing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: widget.period)
        ..repeat(reverse: true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (motionReduced(context)) {
      _c.stop();
      _c.value = 0;
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) => Transform.scale(
        scale: 1 + widget.amount * Curves.easeInOut.transform(_c.value),
        child: child,
      ),
    );
  }
}

/// Cincin riak yang memancar dari titik tengah (radar). Dipakai oleh painter
/// lain; [phase] 0..1 berulang.
void paintRipples(
  Canvas canvas,
  Offset center,
  double fromRadius,
  double toRadius,
  double phase,
  Color color, {
  int count = 2,
  double alpha = 0.35,
}) {
  for (var i = 0; i < count; i++) {
    final p = (phase + i / count) % 1.0;
    final r = fromRadius + (toRadius - fromRadius) * Curves.easeOut.transform(p);
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = color.withValues(alpha: alpha * (1 - p)),
    );
  }
}

/// Satelit bercahaya yang mengorbit di sepanjang lingkaran [radius].
void paintSatellites(
  Canvas canvas,
  Offset center,
  double radius,
  double angle,
  Color color, {
  int count = 3,
  double dot = 2.6,
}) {
  final glow = Paint()
    ..color = color.withValues(alpha: 0.7)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
  final core = Paint()..color = Colors.white.withValues(alpha: 0.95);
  for (var i = 0; i < count; i++) {
    final a = angle + i / count * math.pi * 2;
    final p = center + Offset(math.cos(a), math.sin(a)) * radius;
    // Ekor pendek di belakang satelit.
    for (var k = 1; k <= 4; k++) {
      final ta = a - k * 0.07;
      final tp = center + Offset(math.cos(ta), math.sin(ta)) * radius;
      canvas.drawCircle(
        tp,
        dot * (1 - k * 0.17),
        Paint()..color = color.withValues(alpha: 0.5 * (1 - k / 5)),
      );
    }
    canvas.drawCircle(p, dot * 2, glow);
    canvas.drawCircle(p, dot, core);
  }
}
