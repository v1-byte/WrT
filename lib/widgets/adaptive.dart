import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'motion.dart';

/// Lebar layar: ponsel < 600, tablet kecil 600–839, tablet / lanskap >= 840.
bool isMediumWidth(BuildContext c) => MediaQuery.sizeOf(c).width >= 600;
bool isWideWidth(BuildContext c) => MediaQuery.sizeOf(c).width >= 840;

/// Memusatkan isi dan membatasi lebarnya di tablet agar baris teks tidak
/// terlalu panjang. Di ponsel tidak mengubah apa pun.
class ContentWidth extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const ContentWidth({
    super.key,
    required this.child,
    this.maxWidth = kContentMaxWidth,
  });

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      );
}

/// Judul bagian yang dikenali pembaca layar sebagai header.
class SectionTitle extends StatelessWidget {
  final String text;
  const SectionTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.m, AppSpace.l, AppSpace.m, AppSpace.s),
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ),
      );
}

/// Kartu seragam (garis tipis, sudut 16) untuk layar-layar baru.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  /// Urutan tampil (0, 1, 2, ...) untuk efek muncul bergantian.
  final int index;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.m),
    this.color,
    this.index = 0,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Reveal(
      index: index,
      child: Card(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: color ?? scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
