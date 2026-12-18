import 'dart:ui' show Color;

/// Warna merek AiCC. Sumber tunggalnya di sini; salinan Kotlin ada di
/// android/.../overlay/AiccColors.kt dan test `aicc_colors_sync_test.dart`
/// menjaga keduanya tetap sama persis.
class AiccColors {
  AiccColors._();

  /// Oranye neon logo AiC-C.
  static const Color neon = Color(0xFFFF9800);
  static const Color neonDeep = Color(0xFFE65100);

  /// Latar gelap ikon dan kartu.
  static const Color ink = Color(0xFF14100C);

  /// Tingkat risiko: aman, hati-hati, berbahaya.
  static const Color safe = Color(0xFF3DDC84);
  static const Color warn = Color(0xFFFFC107);
  static const Color danger = Color(0xFFFF3D3D);

  /// AiCC Pro.
  static const Color gold = Color(0xFFFFB300);
  static const Color goldDark = Color(0xFF8A5A00);
}
