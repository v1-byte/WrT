import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'logo_flight.dart';
import 'mood.dart';
import 'motion.dart';
import 'particle_network.dart' show PulseIcon;

/// Titik di bola dalam koordinat layar ortografis. [visible] = menghadap kita.
class GlobePoint {
  final double x; // -1..1 kanan
  final double y; // -1..1 atas
  final double z; // >0 = sisi depan
  const GlobePoint(this.x, this.y, this.z);
  bool get visible => z > 0;
}

/// Proyeksi ortografis lintang/bujur (derajat) dengan pusat pandang
/// ([centerLat], [centerLng]). [r] > 1 mengangkat titik dari permukaan (busur).
/// Murni supaya bisa dites.
GlobePoint globeProject(
  double latDeg,
  double lngDeg, {
  required double centerLat,
  required double centerLng,
  double r = 1,
}) {
  final p = latDeg * math.pi / 180;
  final dl = (lngDeg - centerLng) * math.pi / 180;
  final p0 = centerLat * math.pi / 180;
  final x = math.cos(p) * math.sin(dl);
  final y = math.cos(p0) * math.sin(p) - math.sin(p0) * math.cos(p) * math.cos(dl);
  final z = math.sin(p0) * math.sin(p) + math.cos(p0) * math.cos(p) * math.cos(dl);
  return GlobePoint(x * r, y * r, z * r);
}

/// Titik di sepanjang busur lingkaran besar dari a ke b, t = 0..1.
/// Hasilnya (lintang, bujur) dalam derajat.
List<double> greatCircleAt(
    double lat1, double lng1, double lat2, double lng2, double t) {
  final p1 = lat1 * math.pi / 180, l1 = lng1 * math.pi / 180;
  final p2 = lat2 * math.pi / 180, l2 = lng2 * math.pi / 180;
  final a = [math.cos(p1) * math.cos(l1), math.cos(p1) * math.sin(l1), math.sin(p1)];
  final b = [math.cos(p2) * math.cos(l2), math.cos(p2) * math.sin(l2), math.sin(p2)];
  final dot = (a[0] * b[0] + a[1] * b[1] + a[2] * b[2]).clamp(-1.0, 1.0);
  final om = math.acos(dot);
  if (om < 1e-6) return [lat1, lng1];
  final s = math.sin(om);
  final ka = math.sin((1 - t) * om) / s;
  final kb = math.sin(t * om) / s;
  final x = ka * a[0] + kb * b[0];
  final y = ka * a[1] + kb * b[1];
  final z = ka * a[2] + kb * b[2];
  return [
    math.asin(z.clamp(-1.0, 1.0)) * 180 / math.pi,
    math.atan2(y, x) * 180 / math.pi,
  ];
}

/// Kota-kota penanda busur cahaya (lintang, bujur).
const List<List<double>> kGlobeCities = [
  [-6.2, 106.8], // Jakarta
  [1.35, 103.8], // Singapura
  [35.7, 139.7], // Tokyo
  [51.5, -0.1], // London
  [40.7, -74.0], // New York
  [-33.9, 151.2], // Sydney
  [25.2, 55.3], // Dubai
];

/// Globe garis (wireframe) yang berputar dengan busur cahaya antar kota.
/// Bila [targetLat]/[targetLng] diisi, globe berputar menghadap lokasi itu,
/// busur dari kota-kota menyala ke sana, dan titiknya berdenyut.
/// Warna mengikuti [mood]. Patuh pada "Hapus animasi".
class WireGlobe extends StatefulWidget {
  final Color color;
  final Color? color2;
  final Mood mood;
  final double? targetLat;
  final double? targetLng;

  const WireGlobe({
    super.key,
    required this.color,
    this.color2,
    this.mood = Mood.idle,
    this.targetLat,
    this.targetLng,
  });

  @override
  State<WireGlobe> createState() => _WireGlobeState();
}

class _WireGlobeState extends State<WireGlobe>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker = createTicker(_onTick);
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);
  Duration _last = Duration.zero;
  double _clock = 0;
  double _lng = 100; // bujur pusat pandang
  double _lat = 15;
  double _speed = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final tl = widget.targetLng;
    if (tl != null) _lng = tl;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (motionReduced(context)) {
      if (_ticker.isActive) _ticker.stop();
      _frame.value++; // satu bingkai diam
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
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
    _frame.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    var dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt <= 0) return;
    dt = math.min(dt, 0.05);
    _clock += dt;
    _speed += (widget.mood.speed - _speed) * math.min(1.0, dt * 3);
    final tLat = widget.targetLat;
    final tLng = widget.targetLng;
    if (tLat != null && tLng != null) {
      // Menghadap target lewat jalur terpendek, lambat di akhir.
      var d = (tLng - _lng) % 360;
      if (d > 180) d -= 360;
      _lng += d * math.min(1.0, dt * 2.2);
      _lat += (tLat.clamp(-45.0, 60.0) - _lat) * math.min(1.0, dt * 2.2);
    } else {
      _lng = (_lng + dt * 14 * _speed) % 360;
      _lat += (15 - _lat) * math.min(1.0, dt * 2.0);
    }
    _frame.value++;
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ExcludeSemantics(
        child: CustomPaint(
          painter: _GlobePainter(
            repaint: _frame,
            state: this,
            c1: widget.mood.tint(widget.color),
            c2: widget.mood == Mood.idle || widget.mood == Mood.active
                ? (widget.color2 ?? widget.color)
                : widget.mood.tint(widget.color),
            targetLat: widget.targetLat,
            targetLng: widget.targetLng,
            flow: widget.mood == Mood.ok || widget.mood == Mood.active,
          ),
        ),
      ),
    );
  }
}

class _GlobePainter extends CustomPainter {
  final _WireGlobeState state;
  final Color c1, c2;
  final double? targetLat, targetLng;
  final bool flow;

  _GlobePainter({
    required Listenable repaint,
    required this.state,
    required this.c1,
    required this.c2,
    required this.targetLat,
    required this.targetLng,
    required this.flow,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rad = size.shortestSide / 2 * 0.86;
    final c = size.center(Offset.zero);
    final cl = state._lat, cg = state._lng;
    Offset scr(GlobePoint p) => Offset(c.dx + p.x * rad, c.dy - p.y * rad);

    // Piringan dan tepi bola.
    canvas.drawCircle(
      c,
      rad,
      Paint()
        ..shader = RadialGradient(
          colors: [c1.withValues(alpha: 0.10), c1.withValues(alpha: 0.02)],
        ).createShader(Rect.fromCircle(center: c, radius: rad)),
    );
    canvas.drawCircle(
      c,
      rad,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = c1.withValues(alpha: 0.55),
    );

    // Garis lintang dan bujur tiap 30 derajat.
    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    for (var lat = -60; lat <= 60; lat += 30) {
      _poly(canvas, grid..color = c1.withValues(alpha: 0.28), scr, (i) {
        return globeProject(lat.toDouble(), i * 10.0 - 180,
            centerLat: cl, centerLng: cg);
      }, 37);
    }
    for (var lng = -180; lng < 180; lng += 30) {
      _poly(canvas, grid..color = c1.withValues(alpha: 0.28), scr, (i) {
        return globeProject(i * 10.0 - 90, lng.toDouble(),
            centerLat: cl, centerLng: cg);
      }, 19);
    }

    // Busur cahaya. Tanpa target: antar kota berurutan. Dengan target: dari
    // beberapa kota menuju target.
    final arcs = <List<double>>[];
    if (targetLat != null && targetLng != null) {
      for (var i = 0; i < kGlobeCities.length; i += 2) {
        final k = kGlobeCities[i];
        arcs.add([k[0], k[1], targetLat!, targetLng!]);
      }
    } else {
      for (var i = 0; i < kGlobeCities.length; i++) {
        final a = kGlobeCities[i], b = kGlobeCities[(i + 1) % kGlobeCities.length];
        arcs.add([a[0], a[1], b[0], b[1]]);
      }
    }
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    final head = Paint();
    for (var n = 0; n < arcs.length; n++) {
      final a = arcs[n];
      GlobePoint at(double t) {
        final ll = greatCircleAt(a[0], a[1], a[2], a[3], t);
        return globeProject(ll[0], ll[1],
            centerLat: cl, centerLng: cg, r: 1 + 0.22 * math.sin(math.pi * t));
      }

      // Lintasan arc samar.
      arcPaint.color = c2.withValues(alpha: 0.30);
      _poly(canvas, arcPaint, scr, (i) => at(i / 24), 25);

      // Kepala cahaya yang meluncur dengan ekor.
      final phase = (state._clock * 0.35 * (flow ? 1.6 : 1) + n * 0.17) % 1.0;
      for (var k = 0; k < 6; k++) {
        final t = phase - k * 0.025;
        if (t < 0) continue;
        final p = at(t);
        if (!p.visible) continue;
        head.color = c2.withValues(alpha: 0.95 * (1 - k / 6));
        canvas.drawCircle(scr(p), 2.4 - k * 0.25, head);
      }
    }

    // Titik kota.
    final dot = Paint()..color = c2.withValues(alpha: 0.9);
    for (final k in kGlobeCities) {
      final p = globeProject(k[0], k[1], centerLat: cl, centerLng: cg);
      if (p.visible) canvas.drawCircle(scr(p), 1.8, dot);
    }

    // Lokasi target: titik terang dengan riak berdenyut.
    if (targetLat != null && targetLng != null) {
      final p = globeProject(targetLat!, targetLng!, centerLat: cl, centerLng: cg);
      if (p.visible) {
        final o = scr(p);
        final t = (state._clock * 0.9) % 1.0;
        canvas.drawCircle(
          o,
          4 + 12 * t,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = c2.withValues(alpha: 0.8 * (1 - t)),
        );
        canvas.drawCircle(o, 3.4, Paint()..color = c2);
      }
    }
  }

  /// Menggambar polyline hanya pada bagian yang menghadap kita.
  void _poly(Canvas canvas, Paint paint, Offset Function(GlobePoint) scr,
      GlobePoint Function(int) pt, int n) {
    final path = Path();
    var pen = false;
    for (var i = 0; i < n; i++) {
      final p = pt(i);
      if (!p.visible) {
        pen = false;
        continue;
      }
      final o = scr(p);
      if (pen) {
        path.lineTo(o.dx, o.dy);
      } else {
        path.moveTo(o.dx, o.dy);
        pen = true;
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _GlobePainter old) =>
      old.c1 != c1 ||
      old.c2 != c2 ||
      old.targetLat != targetLat ||
      old.targetLng != targetLng ||
      old.flow != flow;
}

/// Banner WRT Web: gradien + globe garis di kanan, teks di kiri. Pengganti
/// rantai partikel; warna globe mengikuti [mood] (hasil Penjaga IP).
class GlobeBanner extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final Color background;
  final Color accent;
  final Color accent2;
  final Color foreground;
  final Mood mood;
  final double? targetLat;
  final double? targetLng;

  const GlobeBanner({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.background,
    required this.accent,
    required this.accent2,
    required this.foreground,
    this.mood = Mood.idle,
    this.targetLat,
    this.targetLng,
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
          child: SizedBox(
            height: 132,
            child: Stack(
              children: [
                Positioned(
                  right: -14,
                  top: 0,
                  bottom: 0,
                  width: 140,
                  child: WireGlobe(
                    color: tinted,
                    color2: tinted2,
                    mood: mood,
                    targetLat: targetLat,
                    targetLng: targetLng,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 120, 14),
                  child: Row(
                    children: [
                      LogoFlightTarget(
                        child: PulseIcon(icon: icon, color: tinted),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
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
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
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
      ),
    );
  }
}
