import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'motion.dart';

/// Satu titik temuan di radar. Posisi ditentukan sudut + jarak dari pusat.
class RadarBlip {
  final double angle; // radian
  final double radius; // 0..1 dari pusat
  final Color color;
  final bool pulse;

  const RadarBlip(this.angle, this.radius, this.color, {this.pulse = false});

  /// Posisi tetap yang diturunkan dari [key], jadi titik yang sama selalu
  /// muncul di tempat yang sama.
  factory RadarBlip.seeded(String key, Color color, {bool pulse = false}) {
    var h = 2166136261;
    for (final u in key.codeUnits) {
      h ^= u;
      h = (h * 16777619) & 0x7FFFFFFF;
    }
    final a = (h % 3600) / 3600 * math.pi * 2;
    final r = 0.28 + ((h >> 8) % 1000) / 1000 * 0.62;
    return RadarBlip(a, r, color, pulse: pulse);
  }
}

/// Radar sonar: bezel bertanda skala, cincin putus-putus, sinar tipis dengan
/// jejak bergaris yang memudar, dan titik temuan yang berkedip terang saat
/// tersapu lalu meninggalkan cincin gema yang melebar. Titik yang butuh
/// perhatian ([RadarBlip.pulse]) berbentuk belah ketupat dan terus berdenyut.
///
/// Dipakai di Cek keamanan (skor kebocoran) dan ringkasan kesiapan.
class RadarScan extends StatefulWidget {
  final double size;
  final List<RadarBlip> blips;
  final Color? color;
  final Duration period;

  const RadarScan({
    super.key,
    this.size = 160,
    this.blips = const [],
    this.color,
    this.period = const Duration(milliseconds: 3000),
  });

  @override
  State<RadarScan> createState() => _RadarScanState();
}

class _RadarScanState extends State<RadarScan>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: widget.period);
  bool _static = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _static = motionReduced(context);
    if (_static) {
      _c.stop();
      _c.value = 0.3;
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
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _RadarPainter(
            progress: _c,
            blips: widget.blips,
            color: color,
            isStatic: _static,
          ),
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  final Animation<double> progress;
  final List<RadarBlip> blips;
  final Color color;
  final bool isStatic;

  _RadarPainter({
    required this.progress,
    required this.blips,
    required this.color,
    required this.isStatic,
  }) : super(repaint: progress);

  static const _tau = math.pi * 2;
  static const _trailSteps = 28;
  static const _trailSpan = 1.15; // radian

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) / 2 - 1;
    if (r <= 8) return;
    final k = r / 80; // skala relatif ke ukuran 160
    final hair = math.max(0.7, 0.9 * k);

    // Dasar piringan.
    canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: 0.05));

    // Bezel: skala 72 tanda, tiap kelipatan 6 lebih panjang.
    final tick = Paint()
      ..strokeWidth = hair
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.45);
    for (var i = 0; i < 72; i++) {
      final a = i / 72 * _tau;
      final long = i % 6 == 0;
      final len = (long ? 7.0 : 3.5) * k;
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + d * (r - len), c + d * r, tick);
    }

    // Cincin putus-putus.
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = hair
      ..color = color.withValues(alpha: 0.22);
    for (final f in const [0.34, 0.62, 0.88]) {
      _dashedCircle(canvas, c, r * f, dash, 36);
    }

    final a = progress.value * _tau;

    // Jejak sinar: garis tipis yang makin pudar ke belakang.
    final trail = Paint()
      ..strokeWidth = math.max(1.0, 1.4 * k)
      ..strokeCap = StrokeCap.butt;
    final rEdge = r - 8 * k;
    for (var i = _trailSteps; i >= 1; i--) {
      final f = i / _trailSteps; // 1 = paling jauh di belakang
      final ang = a - f * _trailSpan;
      trail.color = color.withValues(alpha: 0.42 * math.pow(1 - f, 1.6));
      final d = Offset(math.cos(ang), math.sin(ang));
      canvas.drawLine(c + d * (r * 0.06), c + d * rEdge, trail);
    }

    // Sinar utama.
    final head = Offset(math.cos(a), math.sin(a));
    canvas.drawLine(
      c + head * (r * 0.06),
      c + head * rEdge,
      Paint()
        ..strokeWidth = math.max(1.4, 1.8 * k)
        ..strokeCap = StrokeCap.round
        ..color = color,
    );

    // Titik temuan.
    for (final b in blips) {
      final p =
          c + Offset(math.cos(b.angle), math.sin(b.angle)) * (r * b.radius);
      var delta = (a - b.angle) % _tau;
      if (delta < 0) delta += _tau;
      final since = delta / _tau; // 0 = baru tersapu
      final flash = isStatic ? 0.0 : math.pow(1 - since, 4).toDouble();
      final base = isStatic ? 0.9 : 0.35 + 0.65 * (1 - since);
      final s = (2.8 + 2.6 * flash) * math.max(0.75, k);

      if (flash > 0.02) {
        canvas.drawCircle(
          p,
          s * 2.6,
          Paint()
            ..color = b.color.withValues(alpha: 0.5 * flash)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, s),
        );
      }

      // Cincin gema yang melebar sesaat setelah tersapu.
      if (!isStatic && since < 0.28) {
        final e = since / 0.28;
        canvas.drawCircle(
          p,
          s + s * 4 * e,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = hair
            ..color = b.color.withValues(alpha: 0.7 * (1 - e)),
        );
      }

      final fill = Paint()..color = b.color.withValues(alpha: base);
      if (b.pulse) {
        // Belah ketupat + denyut tetap untuk temuan yang butuh perhatian.
        final d = s * 1.35;
        canvas.drawPath(
          Path()
            ..moveTo(p.dx, p.dy - d)
            ..lineTo(p.dx + d, p.dy)
            ..lineTo(p.dx, p.dy + d)
            ..lineTo(p.dx - d, p.dy)
            ..close(),
          fill,
        );
        if (!isStatic) {
          final t = (progress.value * 3) % 1;
          canvas.drawCircle(
            p,
            d + d * 2.4 * t,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = hair
              ..color = b.color.withValues(alpha: 0.55 * (1 - t)),
          );
        }
      } else {
        canvas.drawCircle(p, s, fill);
      }
    }

    // Pusat.
    canvas.drawCircle(c, math.max(2.2, 2.6 * k), Paint()..color = color);
    canvas.drawCircle(
      c,
      math.max(4.5, 6 * k),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hair
        ..color = color.withValues(alpha: 0.5),
    );
  }

  void _dashedCircle(Canvas canvas, Offset c, double rad, Paint p, int n) {
    final rect = Rect.fromCircle(center: c, radius: rad);
    final step = _tau / n;
    for (var i = 0; i < n; i++) {
      canvas.drawArc(rect, i * step, step * 0.55, false, p);
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter old) =>
      old.color != color || old.blips != blips || old.isStatic != isStatic;
}
