import 'package:flutter/material.dart';
import '../services/leak_check.dart' show LeakStatus;

/// Jarak dan sudut yang dipakai di seluruh app, supaya tata letak seragam.
class AppSpace {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 16;
  static const double l = 24;
  static const double xl = 32;
}

class AppRadius {
  static const double control = 12;
  static const double card = 16;
}

/// Lebar maksimum isi di tablet / layar lebar.
const double kContentMaxWidth = 720;

/// Tema seragam: tombol tinggi 52 dengan teks 16, sudut 12, kartu bergaris
/// tipis, target sentuh minimal 48 dp (termasuk tombol ikon) supaya mudah
/// ditekan oleh semua pengguna, juga yang jarinya besar atau baru memakai app.
ThemeData buildAppTheme(Color seed, Brightness brightness) {
  final control = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppRadius.control),
  );
  const label = TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.2, fontSize: 16);
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      filled: true,
    ),
    appBarTheme: const AppBarTheme(centerTitle: false, scrolledUnderElevation: 0),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: control,
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: control,
        textStyle: label,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: control,
        textStyle: label,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      extendedTextStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
    segmentedButtonTheme: const SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(48, 48)),
        textStyle: WidgetStatePropertyAll(
          TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: control,
      labelStyle: const TextStyle(fontSize: 14),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    ),
    listTileTheme: const ListTileThemeData(
      minVerticalPadding: 8,
      contentPadding: EdgeInsets.symmetric(horizontal: AppSpace.m),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: control,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surface,
      labelType: NavigationRailLabelType.all,
    ),
  );
}

/// Warna status yang kontras di tema terang maupun gelap. Status selalu
/// ditampilkan bersama ikon dan teks, bukan hanya warna.
Color leakStatusColor(BuildContext context, LeakStatus s) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final scheme = Theme.of(context).colorScheme;
  return switch (s) {
    LeakStatus.ok => dark ? const Color(0xFF81C784) : const Color(0xFF2E7D32),
    LeakStatus.warn => dark ? const Color(0xFFFFB74D) : const Color(0xFFB26A00),
    LeakStatus.fail => scheme.error,
    LeakStatus.unknown => scheme.outline,
  };
}

IconData leakStatusIcon(LeakStatus s) => switch (s) {
      LeakStatus.ok => Icons.check_circle_outline,
      LeakStatus.warn => Icons.warning_amber_rounded,
      LeakStatus.fail => Icons.error_outline,
      LeakStatus.unknown => Icons.help_outline,
    };

/// Warna nilai (A..E) untuk cincin skor.
Color gradeColor(BuildContext context, String grade) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (grade) {
    'A' || 'B' => dark ? const Color(0xFF81C784) : const Color(0xFF2E7D32),
    'C' => dark ? const Color(0xFFFFB74D) : const Color(0xFFB26A00),
    _ => Theme.of(context).colorScheme.error,
  };
}
