import 'package:flutter/material.dart';

/// Teks lencana: angka apa adanya sampai [max], lalu "99+" dst.
String formatBadgeCount(int n, {int max = 99}) => n > max ? '$max+' : '$n';

/// Menempelkan lencana angka kecil di pojok kanan atas [child].
/// Lencana disembunyikan saat [count] <= 0 dan dikeluarkan dari pohon
/// semantik, karena label tombol pemiliknya sudah memuat angkanya.
class CountBadge extends StatelessWidget {
  final Widget child;
  final int count;
  final Color color;
  final int max;

  const CountBadge({
    super.key,
    required this.child,
    required this.count,
    this.color = Colors.red,
    this.max = 99,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        if (count > 0)
          Positioned(
            right: -8,
            top: -8,
            child: ExcludeSemantics(
              child: Container(
                constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  formatBadgeCount(count, max: max),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
