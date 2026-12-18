import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'motion.dart';

enum ShieldState { off, active, leak }

/// Perisai dua keping bergerigi.
///
/// - [ShieldState.off]: kedua keping terbuka lebar, hanya garis tipis.
/// - [ShieldState.active]: kepingnya meluncur, saling mengunci seperti
///   puzzle, lalu cincin kilat melebar sekali dan centang tergambar.
///   Setelah itu perisai bernapas pelan.
/// - [ShieldState.leak]: kepingnya bergetar dan berhenti dengan celah merah
///   yang berdenyut, ditandai tanda seru.
class ShieldBadge extends StatefulWidget {
  final ShieldState state;
  final double size;
  final Color? activeColor;
  final Color? leakColor;

  const ShieldBadge({
    super.key,
    required this.state,
    this.size = 64,
    this.activeColor,
    this.leakColor,
  });

  @override
  State<ShieldBadge> createState() => _ShieldBadgeState();
}

class _ShieldBadgeState extends State<ShieldBadge>
    with TickerProviderStateMixin {
  late final AnimationController _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );
  late final AnimationController _idle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _t.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = motionReduced(context);
    if (_reduced) {
      _t.value = 1;
      _idle.stop();
      _idle.value = 0;
    } else if (!_idle.isAnimating) {
      _idle.repeat();
    }
  }

  @override
  void didUpdateWidget(ShieldBadge old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state) {
      if (_reduced) {
        _t.value = 1;
      } else {
        _t.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _t.dispose();
    _idle.dispose();
    super.dispose();
  }

  String get _label => switch (widget.state) {
        ShieldState.off => 'Perlindungan mati',
        ShieldState.active => 'Perlindungan aktif',
        ShieldState.leak => 'Ada kebocoran',
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: _label,
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.square(widget.size),
            painter: _ShieldPainter(
              state: widget.state,
              t: _t,
              idle: _idle,
              ok: widget.activeColor ?? const Color(0xFF2E9E5B),
              bad: widget.leakColor ?? scheme.error,
              off: scheme.outline,
            ),
          ),
        ),
      ),
    );
  }
}

class _ShieldPainter extends CustomPainter {
  final ShieldState state;
  final Animation<double> t;
  final Animation<double> idle;
  final Color ok, bad, off;

  _ShieldPainter({
    required this.state,
    required this.t,
    required this.idle,
    required this.ok,
    required this.bad,
    required this.off,
  }) : super(repaint: Listenable.merge([t, idle]));

  // Garis belah bergerigi (x relatif ke tengah, y relatif ke tinggi).
  static const _zig = <Offset>[
    Offset(0.00, 0.00),
    Offset(-0.05, 0.16),
    Offset(0.05, 0.31),
    Offset(-0.05, 0.47),
    Offset(0.05, 0.63),
    Offset(-0.05, 0.80),
    Offset(0.00, 1.00),
  ];

  Path _shield(double w, double h) => Path()
    ..moveTo(w * 0.5, h * 0.04)
    ..cubicTo(w * 0.62, h * 0.14, w * 0.80, h * 0.18, w * 0.92, h * 0.18)
    ..lineTo(w * 0.92, h * 0.50)
    ..cubicTo(w * 0.92, h * 0.74, w * 0.72, h * 0.90, w * 0.5, h * 0.97)
    ..cubicTo(w * 0.28, h * 0.90, w * 0.08, h * 0.74, w * 0.08, h * 0.50)
    ..lineTo(w * 0.08, h * 0.18)
    ..cubicTo(w * 0.20, h * 0.18, w * 0.38, h * 0.14, w * 0.5, h * 0.04)
    ..close();

  List<Offset> _zigPts(double w, double h) =>
      [for (final z in _zig) Offset(w * 0.5 + z.dx * w, z.dy * h)];

  Path _half(double w, double h, bool left) {
    final p = Path()..moveTo(left ? -w : 2 * w, -h * 0.1);
    final pts = _zigPts(w, h);
    p.lineTo(pts.first.dx, -h * 0.1);
    for (final o in pts) {
      p.lineTo(o.dx, o.dy);
    }
    p.lineTo(pts.last.dx, h * 1.1);
    p.lineTo(left ? -w : 2 * w, h * 1.1);
    p.close();
    return p;
  }

  Path _trim(Path p, double frac) {
    frac = frac.clamp(0.0, 1.0);
    final out = Path();
    for (final m in p.computeMetrics()) {
      out.addPath(m.extractPath(0, m.length * frac), Offset.zero);
    }
    return out;
  }

  double _seg(double v, double a, double b) =>
      ((v - a) / (b - a)).clamp(0.0, 1.0);

  double _lerp(double a, double b, double f) => a + (b - a) * f;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final tv = t.value;
    final pulse = 0.5 + 0.5 * math.sin(idle.value * math.pi * 2);
    final color = switch (state) {
      ShieldState.off => off,
      ShieldState.active => ok,
      ShieldState.leak => bad,
    };

    // Lebar celah antar keping.
    final gapFrac = switch (state) {
      ShieldState.off =>
        _lerp(0.22, 0.12, Curves.easeOutCubic.transform(_seg(tv, 0, 0.6))),
      ShieldState.active =>
        _lerp(0.22, 0.0, Curves.easeOutBack.transform(_seg(tv, 0, 0.6))),
      ShieldState.leak =>
        _lerp(0.22, 0.07, Curves.easeOutCubic.transform(_seg(tv, 0, 0.45))),
    };
    final gap = gapFrac * w;

    final shield = _shield(w, h);
    final fillA = switch (state) {
      ShieldState.off => 0.0,
      ShieldState.active => 0.12 + 0.10 * _seg(tv, 0.4, 1.0),
      ShieldState.leak => 0.14,
    };
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.055
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = state == ShieldState.off ? color.withValues(alpha: 0.7) : color;

    canvas.save();
    if (state == ShieldState.leak) {
      final dx = math.sin(tv * math.pi * 9) * (1 - tv) * w * 0.045;
      canvas.translate(dx, 0);
    }

    // Napas halus perisai aktif.
    if (state == ShieldState.active && tv >= 1) {
      canvas.drawPath(
        shield,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.09
          ..color = color.withValues(alpha: 0.10 + 0.16 * pulse)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.06),
      );
    }

    // Dua keping.
    final seam = (gap / (w * 0.05)).clamp(0.0, 1.0);
    for (final left in [true, false]) {
      canvas.save();
      canvas.translate(left ? -gap / 2 : gap / 2, 0);
      canvas.clipPath(_half(w, h, left));
      if (fillA > 0) {
        canvas.drawPath(
          shield,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                color.withValues(alpha: fillA * 1.6),
                color.withValues(alpha: fillA * 0.5),
              ],
            ).createShader(Rect.fromLTWH(0, 0, w, h)),
        );
      }
      canvas.drawPath(shield, stroke);
      canvas.restore();
    }

    // Tepi belah: tampak selama masih ada celah.
    if (seam > 0) {
      final pts = _zigPts(w, h);
      final edgeAlpha = (state == ShieldState.leak ? 0.55 + 0.45 * pulse : 0.7) * seam;
      final edge = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.04
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: edgeAlpha);
      for (final dir in const [-1.0, 1.0]) {
        final path = Path()
          ..moveTo(pts.first.dx + dir * gap / 2, pts.first.dy);
        for (final o in pts.skip(1)) {
          path.lineTo(o.dx + dir * gap / 2, o.dy);
        }
        canvas.drawPath(path, edge);
      }
    }

    if (state == ShieldState.active) {
      // Cincin kilat sekali, tepat saat keping mengunci.
      final flash = _seg(tv, 0.55, 1.0);
      if (flash > 0 && flash < 1) {
        canvas.save();
        canvas.translate(w / 2, h / 2);
        final s = 1 + 0.38 * Curves.easeOut.transform(flash);
        canvas.scale(s, s);
        canvas.translate(-w / 2, -h / 2);
        canvas.drawPath(
          shield,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.03
            ..color = color.withValues(alpha: 0.55 * (1 - flash)),
        );
        canvas.restore();
      }
      final check = Path()
        ..moveTo(w * 0.30, h * 0.52)
        ..lineTo(w * 0.45, h * 0.67)
        ..lineTo(w * 0.72, h * 0.38);
      canvas.drawPath(_trim(check, _seg(tv, 0.6, 0.95)), stroke);
    } else if (state == ShieldState.leak) {
      final a = _seg(tv, 0.45, 0.8);
      if (a > 0) {
        final mark = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.07
          ..strokeCap = StrokeCap.round
          ..color = bad.withValues(alpha: a);
        canvas.drawLine(
            Offset(w * 0.5, h * 0.30), Offset(w * 0.5, h * 0.56), mark);
        canvas.drawCircle(
            Offset(w * 0.5, h * 0.71), w * 0.04, Paint()..color = bad.withValues(alpha: a));
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShieldPainter old) =>
      old.state != state || old.ok != ok || old.bad != bad || old.off != off;
}
