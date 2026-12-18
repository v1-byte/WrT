import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'motion.dart';

/// Teks yang, saat nilainya berubah, berganti lewat efek "dekode": setiap
/// karakter berkedip dengan huruf acak lalu terkunci ke nilai akhirnya pada
/// saat yang berbeda-beda (urutan acak, condong ke kanan), bukan menyapu
/// rata dari kiri. Angka tetap angka, huruf tetap huruf (besar/kecil
/// dipertahankan), tanda baca dan spasi tetap di tempat agar lebar tidak
/// melompat. Huruf acak selalu berbeda dari huruf aslinya.
///
/// Pembaca layar hanya membaca nilai akhirnya. Bila animasi dimatikan di
/// pengaturan aksesibilitas, nilai baru langsung tampil.
class ScrambleText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final Duration duration;
  final bool animateOnFirstBuild;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  const ScrambleText(
    this.text, {
    super.key,
    this.style,
    this.duration = const Duration(milliseconds: 650),
    this.animateOnFirstBuild = false,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  @override
  State<ScrambleText> createState() => _ScrambleTextState();
}

class _ScrambleTextState extends State<ScrambleText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: widget.duration);

  static const _lower = 'abcdefghijklmnopqrstuvwxyz';
  static const _upper = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const _digit = '0123456789';
  static const _flickerMs = 45;

  bool _started = false;
  List<double> _lockAt = const [];

  @override
  void initState() {
    super.initState();
    _c.value = 1;
    _plan();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.animateOnFirstBuild && !_started) {
      _started = true;
      if (!motionReduced(context)) _c.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(ScrambleText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _plan();
      if (!motionReduced(context)) {
        _c.duration = widget.duration;
        _c.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Saat (0..1) tiap karakter terkunci. Paling cepat 0.15 supaya awal
  /// animasi selalu terlihat teracak; condong ke kanan agar ujung teks
  /// menyusul terakhir.
  void _plan() {
    final s = widget.text;
    var seed = s.length * 31;
    for (final u in s.codeUnits) {
      seed = (seed * 131 + u) & 0x7FFFFFFF;
    }
    final rnd = math.Random(seed);
    final n = s.length;
    _lockAt = [
      for (var i = 0; i < n; i++)
        0.15 + 0.6 * rnd.nextDouble() + 0.25 * (n <= 1 ? 1 : i / (n - 1)),
    ];
  }

  String _pick(String pool, String not, math.Random rnd) {
    var ch = pool[rnd.nextInt(pool.length)];
    if (ch == not) ch = pool[(pool.indexOf(ch) + 1) % pool.length];
    return ch;
  }

  String _scrambled(double t) {
    final s = widget.text;
    if (t >= 1 || s.isEmpty) return s;
    final frame = (t * widget.duration.inMilliseconds / _flickerMs).floor();
    final rnd = math.Random(frame * 7919 + s.length);
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (t >= _lockAt[i]) {
        b.write(ch);
      } else if (_digit.contains(ch)) {
        b.write(_pick(_digit, ch, rnd));
      } else if (_lower.contains(ch)) {
        b.write(_pick(_lower, ch, rnd));
      } else if (_upper.contains(ch)) {
        b.write(_pick(_upper, ch, rnd));
      } else {
        b.write(ch);
      }
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.text,
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => Text(
            _scrambled(_c.value),
            style: widget.style,
            maxLines: widget.maxLines,
            overflow: widget.overflow,
            textAlign: widget.textAlign,
          ),
        ),
      ),
    );
  }
}
