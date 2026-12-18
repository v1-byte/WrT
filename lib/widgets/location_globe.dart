import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'motion.dart';

/// Globe titik-titik yang memutar ke lokasi terpilih. Saat [dropToken]
/// berubah (lokasi tiruan diterapkan): garis lengkung terlukis dari lokasi
/// asal ke lokasi baru, pin jatuh dan memantul, lalu riak menyebar.
/// Pin berisi bila [applied], hanya garis tepi bila baru dipilih.
class LocationGlobe extends StatefulWidget {
  final double lat;
  final double lng;
  final double? fromLat;
  final double? fromLng;
  final bool applied;
  final int dropToken;
  final double height;
  final Color? color;
  final Color? pinColor;

  const LocationGlobe({
    super.key,
    required this.lat,
    required this.lng,
    this.fromLat,
    this.fromLng,
    this.applied = false,
    this.dropToken = 0,
    this.height = 200,
    this.color,
    this.pinColor,
  });

  @override
  State<LocationGlobe> createState() => _LocationGlobeState();
}

class _Model {
  double fromLon, fromLat, toLon, toLat;
  // Garis lengkung (disimpan saat penerapan).
  double? arcLat1, arcLng1, arcLat2, arcLng2;
  _Model(this.fromLon, this.fromLat)
      : toLon = fromLon,
        toLat = fromLat;
}

class _LocationGlobeState extends State<LocationGlobe>
    with TickerProviderStateMixin {
  late final AnimationController _sway =
      AnimationController(vsync: this, duration: const Duration(seconds: 9));
  late final AnimationController _turn = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 950));
  late final AnimationController _drop = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1700));
  late final _Model _m = _Model(widget.lng, _tilt(widget.lat));
  bool _reduced = false;

  static double _tilt(double lat) => lat.clamp(-55.0, 55.0) * 0.8;

  @override
  void initState() {
    super.initState();
    _turn.value = 1;
    _drop.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = motionReduced(context);
    if (_reduced) {
      _sway.stop();
      _sway.value = 0;
    } else if (!_sway.isAnimating) {
      _sway.repeat();
    }
  }

  (double, double) _focus() {
    final e = Curves.easeInOutCubic.transform(_turn.value);
    final d = ((_m.toLon - _m.fromLon + 540) % 360) - 180;
    return (_m.fromLon + d * e, _m.fromLat + (_m.toLat - _m.fromLat) * e);
  }

  @override
  void didUpdateWidget(LocationGlobe old) {
    super.didUpdateWidget(old);
    if (old.lat != widget.lat || old.lng != widget.lng) {
      final (lon, lat) = _focus();
      _m.fromLon = lon;
      _m.fromLat = lat;
      _m.toLon = widget.lng;
      _m.toLat = _tilt(widget.lat);
      if (_reduced) {
        _turn.value = 1;
      } else {
        _turn.forward(from: 0);
      }
    }
    if (old.dropToken != widget.dropToken) {
      if (widget.fromLat != null && widget.fromLng != null) {
        _m.arcLat1 = widget.fromLat;
        _m.arcLng1 = widget.fromLng;
        _m.arcLat2 = widget.lat;
        _m.arcLng2 = widget.lng;
      } else {
        _m.arcLat1 = null;
      }
      if (_reduced) {
        _drop.value = 1;
      } else {
        _drop.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _sway.dispose();
    _turn.dispose();
    _drop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: widget.applied
          ? 'Globe: lokasi tiruan aktif'
          : 'Globe: lokasi yang dipilih',
      child: ExcludeSemantics(
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _GlobePainter(
                m: _m,
                turn: _turn,
                sway: _sway,
                drop: _drop,
                color: widget.color ?? scheme.primary,
                pinColor: widget.pinColor ?? scheme.error,
                pinLat: widget.lat,
                pinLng: widget.lng,
                applied: widget.applied,
                reduced: _reduced,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlobePainter extends CustomPainter {
  final _Model m;
  final Animation<double> turn, sway, drop;
  final Color color, pinColor;
  final double pinLat, pinLng;
  final bool applied, reduced;

  _GlobePainter({
    required this.m,
    required this.turn,
    required this.sway,
    required this.drop,
    required this.color,
    required this.pinColor,
    required this.pinLat,
    required this.pinLng,
    required this.applied,
    required this.reduced,
  }) : super(repaint: Listenable.merge([turn, sway, drop]));

  static const _dotCount = 520;
  static final List<List<double>> _dots = () {
    final golden = math.pi * (3 - math.sqrt(5));
    return [
      for (var i = 0; i < _dotCount; i++)
        () {
          final y = 1 - 2 * (i + 0.5) / _dotCount;
          final r = math.sqrt(1 - y * y);
          final th = i * golden;
          return [math.cos(th) * r, y, math.sin(th) * r];
        }(),
    ];
  }();

  static double _rad(double d) => d * math.pi / 180;
  double _seg(double v, double a, double b) =>
      ((v - a) / (b - a)).clamp(0.0, 1.0);

  // Rotasi vektor dunia ke ruang layar: putar sumbu Y lalu miringkan.
  late double _l0, _cl, _sl, _ct, _st;

  List<double> _rot(double x, double y, double z) {
    final x1 = x * _cl - z * _sl;
    final z1 = x * _sl + z * _cl;
    final y2 = y * _ct - z1 * _st;
    final z2 = y * _st + z1 * _ct;
    return [x1, y2, z2];
  }

  List<double> _vec(double lat, double lng, [double lift = 1]) {
    final ll = _rad(lat), lg = _rad(lng);
    return [
      math.cos(ll) * math.sin(lg) * lift,
      math.sin(ll) * lift,
      math.cos(ll) * math.cos(lg) * lift,
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2, cy = size.height / 2;
    final R = math.min(size.width, size.height) / 2 * 0.86;
    if (R < 20) return;
    final k = R / 90;

    // Fokus saat ini (lon, kemiringan) + goyangan halus.
    final e = Curves.easeInOutCubic.transform(turn.value);
    final d = ((m.toLon - m.fromLon + 540) % 360) - 180;
    final lon = m.fromLon + d * e;
    final tilt = m.fromLat + (m.toLat - m.fromLat) * e;
    final swayDeg = reduced ? 0.0 : math.sin(sway.value * math.pi * 2) * 4;
    _l0 = _rad(lon + swayDeg);
    _cl = math.cos(_l0);
    _sl = math.sin(_l0);
    _ct = math.cos(_rad(tilt));
    _st = math.sin(_rad(tilt));

    Offset scr(List<double> v) => Offset(cx + R * v[0], cy - R * v[1]);

    // Halo dan badan bola.
    canvas.drawCircle(
      Offset(cx, cy),
      R * 1.03,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = R * 0.07
        ..color = color.withValues(alpha: 0.22)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, R * 0.06),
    );
    final body = Rect.fromCircle(center: Offset(cx, cy), radius: R);
    canvas.drawCircle(
      Offset(cx, cy),
      R,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.35),
          colors: [color.withValues(alpha: 0.18), color.withValues(alpha: 0.04)],
        ).createShader(body),
    );

    // Garis lintang dan bujur tipis.
    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, 0.6 * k)
      ..color = color.withValues(alpha: 0.14);
    final gridPath = Path();
    void polyline(List<List<double>> pts) {
      var pen = false;
      for (final v in pts) {
        final r = _rot(v[0], v[1], v[2]);
        if (r[2] <= 0) {
          pen = false;
          continue;
        }
        final o = scr(r);
        if (pen) {
          gridPath.lineTo(o.dx, o.dy);
        } else {
          gridPath.moveTo(o.dx, o.dy);
          pen = true;
        }
      }
    }

    for (final la in const [-60.0, -30.0, 0.0, 30.0, 60.0]) {
      polyline([for (var g = -180; g <= 180; g += 6) _vec(la, g.toDouble())]);
    }
    for (var g = -180; g < 180; g += 30) {
      polyline([for (var la = -90; la <= 90; la += 6) _vec(la.toDouble(), g.toDouble())]);
    }
    canvas.drawPath(gridPath, grid);

    // Titik permukaan.
    final dotPaint = Paint();
    for (final p in _dots) {
      final r = _rot(p[0], p[1], p[2]);
      if (r[2] <= 0) continue;
      dotPaint.color = color.withValues(alpha: 0.12 + 0.5 * r[2]);
      canvas.drawCircle(scr(r), (0.7 + 0.8 * r[2]) * math.max(0.8, k), dotPaint);
    }

    canvas.drawCircle(
      Offset(cx, cy),
      R,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, k)
        ..color = color.withValues(alpha: 0.35),
    );

    final dv = drop.value;

    // Garis lengkung asal -> tujuan.
    if (m.arcLat1 != null) {
      final a = _vec(m.arcLat1!, m.arcLng1!);
      final b = _vec(m.arcLat2!, m.arcLng2!);
      final dot = (a[0] * b[0] + a[1] * b[1] + a[2] * b[2]).clamp(-1.0, 1.0);
      final omega = math.acos(dot);
      if (omega > 0.01 && omega < math.pi - 0.01) {
        final so = math.sin(omega);
        final prog = Curves.easeOut.transform(_seg(dv, 0, 0.4));
        final stroke = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(1.4, 1.8 * k);
        Offset? prev;
        Offset? tip;
        const steps = 44;
        for (var i = 0; i <= steps; i++) {
          final f = i / steps * prog;
          final wa = math.sin((1 - f) * omega) / so;
          final wb = math.sin(f * omega) / so;
          final lift = 1 + 0.26 * math.sin(math.pi * f) * math.min(1.0, omega);
          final v = [
            (a[0] * wa + b[0] * wb) * lift,
            (a[1] * wa + b[1] * wb) * lift,
            (a[2] * wa + b[2] * wb) * lift,
          ];
          final r = _rot(v[0], v[1], v[2]);
          if (r[2] < -0.05) {
            prev = null;
            continue;
          }
          final o = scr(r);
          if (prev != null) {
            stroke.color = pinColor.withValues(alpha: 0.25 + 0.65 * (i / steps));
            canvas.drawLine(prev, o, stroke);
          }
          prev = o;
          tip = o;
        }
        if (tip != null && prog < 1) {
          canvas.drawCircle(
            tip,
            3.2 * math.max(0.8, k),
            Paint()
              ..color = pinColor
              ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 2),
          );
        }
        // Titik asal.
        final ro = _rot(a[0], a[1], a[2]);
        if (ro[2] > 0) {
          canvas.drawCircle(
            scr(ro),
            3.4 * math.max(0.8, k),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(1, 1.3 * k)
              ..color = color,
          );
        }
      }
    }

    // Pin di lokasi terpilih.
    final pw = _vec(pinLat, pinLng);
    final pv = _rot(pw[0], pw[1], pw[2]);
    if (pv[2] <= 0.02) return;
    final base = scr(pv);

    final settled = dv >= 1;
    final show = settled || dv >= 0.35;
    if (!show) return;

    final fall = Curves.easeInCubic.transform(_seg(dv, 0.35, 0.62));
    final bounceT = _seg(dv, 0.62, 0.82);
    var lift = 0.0;
    if (!settled) {
      lift = fall < 1
          ? (1 - fall) * R * 1.05
          : math.sin(math.pi * bounceT) * R * 0.10 * (1 - bounceT);
    }

    // Bayangan di permukaan.
    final shadowK = 1 - (lift / (R * 1.05)).clamp(0.0, 1.0);
    canvas.drawOval(
      Rect.fromCenter(
          center: base, width: R * 0.12 * (0.5 + 0.5 * shadowK), height: R * 0.04),
      Paint()..color = Colors.black.withValues(alpha: 0.28 * shadowK),
    );

    // Riak.
    if (!settled) {
      for (var j = 0; j < 3; j++) {
        final rp = _seg(dv, 0.62 + j * 0.07, 1.0);
        if (rp <= 0 || rp >= 1) continue;
        final rad = R * 0.42 * Curves.easeOut.transform(rp);
        canvas.drawOval(
          Rect.fromCenter(center: base, width: rad * 2, height: rad * 1.4),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1, 1.6 * k)
            ..color = pinColor.withValues(alpha: 0.6 * (1 - rp)),
        );
      }
    }

    // Badan pin (ujung runcing menyentuh titik).
    final pinTip = Offset(base.dx, base.dy - lift);
    final ph = R * 0.15;
    final pr = R * 0.06;
    final head = Offset(pinTip.dx, pinTip.dy - ph);
    final path = Path()
      ..moveTo(pinTip.dx, pinTip.dy)
      ..lineTo(head.dx - pr * 0.9, head.dy + pr * 0.45)
      ..arcToPoint(Offset(head.dx + pr * 0.9, head.dy + pr * 0.45),
          radius: Radius.circular(pr), largeArc: true, clockwise: true)
      ..close();
    if (applied) {
      canvas.drawPath(path, Paint()..color = pinColor);
      canvas.drawCircle(head, pr * 0.38, Paint()..color = Colors.white);
    } else {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, 1.6 * k)
          ..strokeJoin = StrokeJoin.round
          ..color = pinColor,
      );
      canvas.drawCircle(head, pr * 0.3, Paint()..color = pinColor);
    }
  }

  @override
  bool shouldRepaint(covariant _GlobePainter old) => true;
}
