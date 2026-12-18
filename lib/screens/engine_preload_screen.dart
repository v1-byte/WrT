import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/native_bridge.dart';
import '../widgets/flow_steps.dart';
import '../widgets/fx.dart';
import '../widgets/motion.dart' show motionReduced, Reveal;

class _Step {
  final double at; // 0..1 dari total durasi
  final String label;
  final Future<void> Function()? run;
  const _Step(this.at, this.label, [this.run]);
}

/// Animasi pra-muat engine setelah persetujuan: [duration] (15 detik) dengan
/// cincin berputar, bilah progres, dan log. Selama animasi, pemeriksaan
/// sungguhan berjalan (jaringan, lokasi, overlay, daftar aplikasi) dan hasilnya
/// ("OK" atau "dilewati") ditulis di log. Durasinya tetap: bukan waktu yang
/// dibutuhkan pemeriksaan, melainkan jeda siap-pakai.
class EnginePreloadScreen extends StatefulWidget {
  final VoidCallback onReady;

  /// Pemuatan daftar aplikasi (mis. `AppState.refreshApps`). Opsional.
  final Future<void> Function()? loadApps;
  final Duration duration;

  const EnginePreloadScreen({
    super.key,
    required this.onReady,
    this.loadApps,
    this.duration = const Duration(seconds: 15),
  });

  @override
  State<EnginePreloadScreen> createState() => _EnginePreloadScreenState();
}

class _EnginePreloadScreenState extends State<EnginePreloadScreen>
    with TickerProviderStateMixin {
  late final AnimationController _t =
      AnimationController(vsync: this, duration: widget.duration);
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: const Duration(seconds: 6))
        ..repeat();
  late final List<_Step> _steps = [
    const _Step(0.00, 'Menyalakan engine inti'),
    _Step(0.14, 'Memuat profil & fingerprint',
        () async => SharedPreferences.getInstance().then((_) {})),
    _Step(0.28, 'Memeriksa jaringan',
        () async => NativeBridge.networkStatus().then((_) {})),
    _Step(0.42, 'Menyiapkan modul lokasi',
        () async => NativeBridge.mockLocationStatus().then((_) {})),
    _Step(0.56, 'Menyiapkan overlay status',
        () async => NativeBridge.canDrawOverlays().then((_) {})),
    _Step(0.70, 'Memuat daftar aplikasi',
        widget.loadApps == null ? null : () => widget.loadApps!()),
    const _Step(0.90, 'Engine siap'),
  ];
  final List<String> _log = [];
  final Map<int, String> _result = {};
  int _next = 0;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _t.addListener(_onTick);
    _t.addStatusListener((s) async {
      if (s != AnimationStatus.completed || _finished) return;
      _finished = true;
      try {
        await HapticFeedback.lightImpact();
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (mounted) widget.onReady();
    });
    _t.forward();
  }

  void _onTick() {
    var changed = false;
    while (_next < _steps.length && _t.value >= _steps[_next].at) {
      final i = _next++;
      final s = _steps[i];
      _log.add(s.label);
      changed = true;
      try {
        HapticFeedback.selectionClick();
      } catch (_) {}
      if (s.run != null) {
        s.run!().timeout(const Duration(seconds: 8)).then((_) {
          if (mounted) setState(() => _result[i] = 'OK');
        }).catchError((_) {
          if (mounted) setState(() => _result[i] = 'dilewati');
        });
      }
    }
    // Perbarui bilah progres tiap frame (murah: hanya satu subpohon).
    if (changed && mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // "Hapus animasi": cincin tidak berputar; progres tetap berjalan.
    if (motionReduced(context)) _spin.stop();
  }

  @override
  void dispose() {
    _t.dispose();
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final reduced = motionReduced(context);
    final mono = theme.textTheme.bodySmall
        ?.copyWith(fontFamily: 'monospace', fontSize: 12);
    final shown = _log.length > 5 ? _log.sublist(_log.length - 5) : _log;
    final offset = _log.length - shown.length;
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: AuroraBackdrop(
              colors: [scheme.primary, scheme.secondary, scheme.tertiary],
              intensity: 0.16,
            ),
          ),
          SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const FlowSteps(current: 1),
                const SizedBox(height: 28),
                RepaintBoundary(
                  child: SizedBox(
                    width: 180,
                    height: 180,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: const Size(180, 180),
                          painter: _EnginePainter(
                            reduced ? _t : Listenable.merge([_t, _spin]),
                            _t,
                            _spin,
                            reduced,
                            scheme.primary,
                            scheme.secondary,
                          ),
                        ),
                        ShineSweep(
                          delay: const Duration(milliseconds: 600),
                          period: const Duration(milliseconds: 2600),
                          child: Image.asset(
                            'assets/wrt_logo.png',
                            width: 64,
                            height: 64,
                            errorBuilder: (_, __, ___) => Icon(
                              Icons.shield_outlined,
                              size: 48,
                              color: scheme.primary,
                            ),
                           filterQuality: FilterQuality.high,
),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text('WRT ENGINE',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 3,
                    )),
                const SizedBox(height: 14),
                AnimatedBuilder(
                  animation: _t,
                  builder: (context, _) => Column(
                    children: [
                      Semantics(
                        label: 'Memuat engine',
                        value: '${(_t.value * 100).round()} persen',
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            boxShadow: [
                              BoxShadow(
                                color: scheme.primary
                                    .withValues(alpha: 0.35 * _t.value),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: _t.value,
                              minHeight: 6,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text('${(_t.value * 100).round()}%',
                          style: theme.textTheme.labelMedium),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: 280,
                  height: 5 * 18.0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < shown.length; i++)
                        Reveal(
                          key: ValueKey('log${offset + i}'),
                          offset: const Offset(-0.05, 0),
                          duration: const Duration(milliseconds: 260),
                          child: Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            '› ${shown[i]}'
                            '${_result[offset + i] != null ? '  · ${_result[offset + i]}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: mono?.copyWith(
                              color: i == shown.length - 1
                                  ? scheme.primary
                                  : scheme.onSurface.withValues(alpha: 0.55),
                            ),
                          ),
                        )),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
        ],
      ),
    );
  }
}

class _EnginePainter extends CustomPainter {
  final Animation<double> progress;
  final Animation<double> spin;
  final bool reduced;
  final Color a;
  final Color b;

  _EnginePainter(
    Listenable repaint,
    this.progress,
    this.spin,
    this.reduced,
    this.a,
    this.b,
  ) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final turn = reduced ? 0.3 : spin.value * 2 * math.pi;
    void ring(double r, double start, double sweep, Color col, double w) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        start,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round
          ..color = col,
      );
    }

    // Cahaya inti yang menguat seiring progres.
    canvas.drawCircle(
      c,
      70,
      Paint()
        ..shader = RadialGradient(
          colors: [
            a.withValues(alpha: 0.10 + 0.18 * progress.value),
            a.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: 70)),
    );
    if (!reduced) {
      paintRipples(canvas, c, 40, 90, (spin.value * 3) % 1.0, a, alpha: 0.28);
    }
    final faint = Colors.white.withValues(alpha: 0.10);
    ring(84, 0, 2 * math.pi, faint, 2);
    ring(68, 0, 2 * math.pi, faint, 2);
    // Cincin luar: busur berputar; cincin dalam: berlawanan arah.
    ring(84, turn, math.pi * 0.8, a, 4);
    ring(84, turn + math.pi, math.pi * 0.3, b, 4);
    ring(68, -turn * 1.6, math.pi * 0.6, b, 3);
    // Cincin progres sungguhan di sisi dalam.
    ring(52, -math.pi / 2, 2 * math.pi * progress.value, a, 3);
    if (!reduced) paintSatellites(canvas, c, 84, turn, b);
  }

  @override
  bool shouldRepaint(_EnginePainter old) =>
      old.a != a || old.b != b || old.reduced != reduced;
}
