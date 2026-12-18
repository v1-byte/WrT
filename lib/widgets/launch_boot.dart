import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'motion.dart';

/// Efek boot mini saat ikon aplikasi di WRT Droid diketuk: ikon aplikasi
/// muncul dengan cincin berputar, lalu beberapa baris log mengetik cepat
/// (dengan getaran halus tiap baris) sebelum aplikasi dibuka.
///
/// Pemakaian:
/// ```dart
/// final boot = LaunchBoot.show(context, appName: app.name, icon: app.icon);
/// await boot?.play();          // ~0,7 detik
/// await AppService.launchApp(...);
/// boot?.close();               // memudar lalu hilang
/// ```
/// Dengan "Hapus animasi", [show] mengembalikan null: tidak ada efek dan
/// tidak ada jeda; panggil dengan `boot?.` agar kasus itu aman.
class LaunchBoot {
  final OverlayEntry _entry;
  final GlobalKey<_LaunchBootViewState> _key;
  bool _removed = false;

  LaunchBoot._(this._entry, this._key);

  static const defaultLines = [
    'Menyiapkan sesi',
    'Menerapkan profil',
    'Membuka aplikasi',
  ];

  static LaunchBoot? show(
    BuildContext context, {
    required String appName,
    Uint8List? icon,
    List<String> lines = defaultLines,
  }) {
    if (motionReduced(context)) return null;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return null;
    final key = GlobalKey<_LaunchBootViewState>();
    final entry = OverlayEntry(
      builder: (_) => _LaunchBootView(
        key: key,
        appName: appName,
        icon: icon,
        lines: lines,
      ),
    );
    overlay.insert(entry);
    return LaunchBoot._(entry, key);
  }

  /// Memutar baris log sampai semuanya tampil. Selesai setelah baris terakhir
  /// sempat terbaca sebentar.
  Future<void> play() async {
    // Tampilan baru ada setelah frame berikutnya.
    await WidgetsBinding.instance.endOfFrame;
    await _key.currentState?.playLines();
  }

  /// Memudarkan lalu mencabut overlay. Aman dipanggil berkali-kali.
  Future<void> close() async {
    if (_removed) return;
    final s = _key.currentState;
    if (s != null) await s.fadeOut();
    if (_removed) return;
    _removed = true;
    _entry.remove();
  }
}

class _LaunchBootView extends StatefulWidget {
  final String appName;
  final Uint8List? icon;
  final List<String> lines;

  const _LaunchBootView({
    super.key,
    required this.appName,
    required this.icon,
    required this.lines,
  });

  @override
  State<_LaunchBootView> createState() => _LaunchBootViewState();
}

class _LaunchBootViewState extends State<_LaunchBootView>
    with TickerProviderStateMixin {
  static const _lineMs = 210;

  late final AnimationController _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..forward();
  late final AnimationController _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();
  int _shown = 0;

  Future<void> playLines() async {
    for (var i = 0; i < widget.lines.length; i++) {
      if (!mounted) return;
      setState(() => _shown = i + 1);
      HapticFeedback.selectionClick();
      await Future<void>.delayed(const Duration(milliseconds: _lineMs));
    }
  }

  Future<void> fadeOut() async {
    if (!mounted) return;
    _ring.stop();
    await _in.reverse();
  }

  @override
  void dispose() {
    _in.dispose();
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mono = theme.textTheme.bodySmall?.copyWith(
      fontFamily: 'monospace',
      fontSize: 12,
    );
    final fade = CurvedAnimation(parent: _in, curve: Curves.easeOutCubic);
    return Semantics(
      liveRegion: true,
      label: 'Membuka ${widget.appName}',
      child: ExcludeSemantics(
        // Menyerap sentuhan agar tidak ada ketukan ganda selama efek.
        child: AbsorbPointer(
          child: FadeTransition(
          opacity: fade,
          child: Material(
            color: Colors.black.withValues(alpha: 0.6),
            child: Center(
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.92, end: 1).animate(fade),
                child: RepaintBoundary(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 92,
                        height: 92,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            CustomPaint(
                              size: const Size(92, 92),
                              painter: _RingPainter(
                                _ring,
                                scheme.primary,
                                scheme.secondary,
                              ),
                            ),
                            _icon(scheme),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        widget.appName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: 220,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var i = 0; i < _shown; i++)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '› ${widget.lines[i]}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: mono?.copyWith(
                                    color: i == _shown - 1
                                        ? scheme.primary
                                        : Colors.white60,
                                  ),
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
          ),
        ),
        ),
      ),
    );
  }

  Widget _icon(ColorScheme scheme) {
    final bytes = widget.icon;
    if (bytes != null && bytes.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.memory(
          bytes,
          width: 52,
          height: 52,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _letter(scheme),
         filterQuality: FilterQuality.high,
),
      );
    }
    return _letter(scheme);
  }

  Widget _letter(ColorScheme scheme) {
    final name = widget.appName;
    return CircleAvatar(
      radius: 26,
      backgroundColor: scheme.primaryContainer,
      child: Text(
        name.isNotEmpty ? name[0].toUpperCase() : '?',
        style: TextStyle(
          color: scheme.onPrimaryContainer,
          fontWeight: FontWeight.bold,
          fontSize: 20,
        ),
      ),
    );
  }
}

/// Cincin tipis dengan busur terang yang berputar, dua warna aksen.
class _RingPainter extends CustomPainter {
  final Animation<double> turn;
  final Color a;
  final Color b;

  _RingPainter(this.turn, this.a, this.b) : super(repaint: turn);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 3;
    final rect = Rect.fromCircle(center: c, radius: r);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: 0.12);
    canvas.drawCircle(c, r, base);
    final start = turn.value * 2 * math.pi;
    canvas.drawArc(
      rect,
      start,
      math.pi * 0.7,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = a,
    );
    canvas.drawArc(
      rect,
      start + math.pi,
      math.pi * 0.35,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = b,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.a != a || old.b != b || old.turn != turn;
}
