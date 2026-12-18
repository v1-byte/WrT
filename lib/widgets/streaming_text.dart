import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'motion.dart';

/// Memecah teks menjadi token "kata + spasi setelahnya". Gabungan semua token
/// selalu sama dengan teks aslinya. Murni supaya bisa dites.
List<String> splitTokens(String text) =>
    RegExp(r'\S+\s*|\s+').allMatches(text).map((m) => m.group(0)!).toList();

/// Opasitas kata berumur [ageMs] dengan fade [fadeMs]; 1 = sudah selesai.
double fadeAlpha(int ageMs, int fadeMs) {
  if (fadeMs <= 0 || ageMs >= fadeMs) return 1;
  if (ageMs <= 0) return 0;
  return Curves.easeOut.transform(ageMs / fadeMs);
}

/// Teks yang kata barunya muncul dengan fade selama balasan AI mengalir.
/// Kata yang sudah ada saat widget dibuat (riwayat) tampil langsung. Tetap
/// bisa dipilih/disalin. Dengan "Hapus animasi" teks tampil biasa.
class FadeInText extends StatefulWidget {
  final String text;
  final TextStyle? style;

  /// true = kata yang baru tiba ikut memudar masuk (mis. balasan sedang mengalir).
  final bool animate;

  const FadeInText({
    super.key,
    required this.text,
    this.style,
    this.animate = false,
  });

  @override
  State<FadeInText> createState() => _FadeInTextState();
}

class _FadeInTextState extends State<FadeInText>
    with SingleTickerProviderStateMixin {
  static const _fadeMs = 320;

  final Stopwatch _sw = Stopwatch()..start();
  Ticker? _ticker;
  List<String> _tokens = const [];
  List<int?> _birth = const []; // null = sudah selesai/tanpa animasi
  String _prev = '';

  @override
  void initState() {
    super.initState();
    _sync(first: true);
  }

  @override
  void didUpdateWidget(FadeInText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _sync(first: false);
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  void _sync({required bool first}) {
    final toks = splitTokens(widget.text);
    final canAnimate = widget.animate && !first && !_reduced();
    final append = !first && widget.text.startsWith(_prev);
    final now = _sw.elapsedMilliseconds;
    final births = <int?>[];
    for (var i = 0; i < toks.length; i++) {
      if (append && i < _birth.length) {
        births.add(_birth[i]);
      } else {
        births.add(append && canAnimate ? now : null);
      }
    }
    _tokens = toks;
    _birth = births;
    _prev = widget.text;
    if (_birth.any((b) => b != null)) {
      final ticker = _ticker ??= createTicker((_) => _onTick());
      if (!ticker.isActive) ticker.start();
    }
  }

  bool _reduced() {
    if (!mounted) return false;
    return motionReduced(context);
  }

  void _onTick() {
    final now = _sw.elapsedMilliseconds;
    var any = false;
    final next = <int?>[];
    for (final b in _birth) {
      if (b != null && now - b < _fadeMs) {
        next.add(b);
        any = true;
      } else {
        next.add(null);
      }
    }
    _birth = next;
    if (!any && _ticker?.isActive == true) _ticker!.stop();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.style ?? DefaultTextStyle.of(context).style;
    final color = base.color ?? Theme.of(context).colorScheme.onSurface;
    final now = _sw.elapsedMilliseconds;
    final spans = <InlineSpan>[];
    final settled = StringBuffer();
    void flush() {
      if (settled.isEmpty) return;
      spans.add(TextSpan(text: settled.toString()));
      settled.clear();
    }

    for (var i = 0; i < _tokens.length; i++) {
      final b = i < _birth.length ? _birth[i] : null;
      final a = b == null ? 1.0 : fadeAlpha(now - b, _fadeMs);
      if (a >= 1) {
        settled.write(_tokens[i]);
      } else {
        flush();
        spans.add(TextSpan(
          text: _tokens[i],
          style: TextStyle(color: color.withValues(alpha: color.a * a)),
        ));
      }
    }
    flush();
    return SelectableText.rich(
      TextSpan(style: base, children: spans),
    );
  }
}

/// Indikator mengetik: tiga titik yang naik-turun bergantian. Diam (tiga titik
/// redup) bila "Hapus animasi" aktif.
class TypingDots extends StatefulWidget {
  final Color color;
  final double size;
  const TypingDots({super.key, required this.color, this.size = 6});

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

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
    final s = widget.size;
    final reduced = motionReduced(context);
    return Semantics(
      label: 'AI sedang mengetik',
      child: ExcludeSemantics(
        child: SizedBox(
          width: s * 5.2,
          height: s * 2.6,
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) => Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < 3; i++)
                  _dot(reduced ? 0 : dotWave(_c.value, i), s),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dot(double w, double s) => Transform.translate(
        offset: Offset(0, -s * 0.7 * w),
        child: Container(
          width: s,
          height: s,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color.withValues(alpha: 0.35 + 0.65 * w),
          ),
        ),
      );
}

/// Gelombang 0..1 untuk titik ke-[index] pada fase [t] (0..1). Tiap titik
/// tertunda sepertiga siklus. Murni supaya bisa dites.
double dotWave(double t, int index) {
  final p = (t - index / 3 / 1.6) % 1.0;
  // Naik di paruh awal 0..0.4 lalu turun; sisanya diam di bawah.
  if (p < 0.2) return Curves.easeOut.transform(p / 0.2);
  if (p < 0.4) return 1 - Curves.easeIn.transform((p - 0.2) / 0.2);
  return 0;
}
