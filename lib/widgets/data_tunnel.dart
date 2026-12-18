import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'motion.dart';

/// Terowongan paket data: titik-titik berekor cahaya mengalir dari HP,
/// menyempit masuk ke proxy, lalu keluar dengan warna lain menuju internet.
/// Tanpa proxy ([viaProxy] false), titik lewat lurus dengan warna asli dan
/// simpul proxy diredupkan.
class DataTunnel extends StatefulWidget {
  final bool viaProxy;
  final String proxyLabel;
  final Color? entryColor;
  final Color? exitColor;
  final double height;

  const DataTunnel({
    super.key,
    required this.viaProxy,
    this.proxyLabel = 'Proxy',
    this.entryColor,
    this.exitColor,
    this.height = 104,
  });

  @override
  State<DataTunnel> createState() => _DataTunnelState();
}

class _DataTunnelState extends State<DataTunnel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  bool _static = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _static = motionReduced(context);
    if (_static) {
      _c.stop();
      _c.value = 0.1;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static const _edge = 34.0; // jarak pusat simpul dari tepi
  static const _nodeR = 22.0;
  static const _cy = 38.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final entry = widget.entryColor ?? scheme.tertiary;
    final exit = widget.exitColor ?? const Color(0xFF2E9E5B);
    final label = widget.viaProxy
        ? 'Data dari HP keluar lewat proxy'
        : 'Data dari HP keluar langsung tanpa proxy';
    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: SizedBox(
          height: widget.height,
          child: LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            Widget node(double x, IconData icon, String text, Color c, {double opacity = 1}) {
              return Positioned(
                left: x - 32,
                top: _cy - _nodeR,
                width: 64,
                child: Opacity(
                  opacity: opacity,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: _nodeR * 2,
                      height: _nodeR * 2,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.withValues(alpha: 0.12),
                        border: Border.all(color: c, width: 1.5),
                      ),
                      child: Icon(icon, size: 22, color: c),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ]),
                ),
              );
            }

            return Stack(children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _TunnelPainter(
                      t: _c,
                      viaProxy: widget.viaProxy,
                      entry: entry,
                      exit: exit,
                      idle: scheme.outline,
                      isStatic: _static,
                    ),
                  ),
                ),
              ),
              node(_edge, Icons.smartphone, 'HP', entry),
              node(
                w / 2,
                Icons.dns_outlined,
                widget.viaProxy ? widget.proxyLabel : 'Tanpa proxy',
                widget.viaProxy ? exit : scheme.outline,
                opacity: widget.viaProxy ? 1 : 0.45,
              ),
              node(
                w - _edge,
                Icons.public,
                'Internet',
                widget.viaProxy ? exit : entry,
              ),
            ]);
          }),
        ),
      ),
    );
  }
}

class _TunnelPainter extends CustomPainter {
  final Animation<double> t;
  final bool viaProxy;
  final Color entry, exit, idle;
  final bool isStatic;

  _TunnelPainter({
    required this.t,
    required this.viaProxy,
    required this.entry,
    required this.exit,
    required this.idle,
    required this.isStatic,
  }) : super(repaint: t);

  static const _n = 7;
  static const _lanes = [-12.0, 0.0, 12.0, -6.0, 6.0, -12.0, 12.0];

  double _smooth(double a, double b, double v) {
    final x = ((v - a) / (b - a)).clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    const cy = _DataTunnelState._cy;
    const r = _DataTunnelState._nodeR;
    final xl = _DataTunnelState._edge + r;
    final xr = w - _DataTunnelState._edge - r;
    final xm = w / 2;
    if (xr - xl < 80) return;

    // Jalur dasar.
    final base = Paint()
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    if (viaProxy) {
      canvas.drawLine(Offset(xl, cy), Offset(xm - r, cy), base..color = entry.withValues(alpha: 0.25));
      canvas.drawLine(Offset(xm + r, cy), Offset(xr, cy), base..color = exit.withValues(alpha: 0.25));
    } else {
      canvas.drawLine(Offset(xl, cy), Offset(xr, cy), base..color = entry.withValues(alpha: 0.25));
    }

    var flash = 0.0;
    for (var i = 0; i < _n; i++) {
      final p = (t.value + i / _n) % 1;
      final lane = _lanes[i % _lanes.length];
      final fadeEnds = _smooth(0, 0.06, p) * (1 - _smooth(0.94, 1, p));

      Offset at(double pp) {
        final x = xl + (xr - xl) * pp;
        if (!viaProxy) return Offset(x, cy + lane * 0.45);
        final d = (pp - 0.5).abs() * 2; // 1 di ujung, 0 di gerbang
        return Offset(x, cy + lane * (0.2 + 0.8 * d));
      }

      Color colorAt(double pp) => viaProxy
          ? Color.lerp(entry, exit, _smooth(0.45, 0.55, pp))!
          : entry;

      if (viaProxy) flash += math.max(0.0, 1 - (p - 0.5).abs() / 0.05);

      // Paket tersembunyi saat berada di dalam simpul proxy.
      bool hidden(double pp) =>
          viaProxy && ((xl + (xr - xl) * pp) - xm).abs() < r;

      // Ekor.
      for (var k = 5; k >= 1; k--) {
        final pk = p - k * 0.013;
        if (pk < 0 || hidden(pk)) continue;
        final a = 0.5 * (1 - k / 6) * fadeEnds;
        canvas.drawCircle(at(pk), 3.0 * (1 - k / 8),
            Paint()..color = colorAt(pk).withValues(alpha: a));
      }
      if (hidden(p)) continue;
      final pos = at(p);
      final c = colorAt(p);
      canvas.drawCircle(
        pos,
        7,
        Paint()
          ..color = c.withValues(alpha: 0.35 * fadeEnds)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      canvas.drawCircle(pos, 3.2, Paint()..color = c.withValues(alpha: fadeEnds));
    }

    // Kilat di gerbang proxy saat paket lewat.
    if (viaProxy && flash > 0.02 && !isStatic) {
      final f = flash.clamp(0.0, 1.0);
      canvas.drawCircle(
        Offset(xm, cy),
        r + 3 + 7 * f,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = exit.withValues(alpha: 0.45 * f),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TunnelPainter old) =>
      old.viaProxy != viaProxy ||
      old.entry != entry ||
      old.exit != exit ||
      old.idle != idle ||
      old.isStatic != isStatic;
}
