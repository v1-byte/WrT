import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import '../services/leak_check.dart' show LeakStatus;
import '../widgets/motion.dart' show FadeSlideTransitionsBuilder;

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
  static const double field = 16;
  static const double pill = 28;
}

/// Sudut "continuous" ala iOS (squircle): lengkungnya menyambung halus ke
/// sisi lurus, tidak seperti busur lingkaran biasa. Flutter menafsirkan radius
/// jenis ini lebih kecil secara visual, jadi dikalikan [_squircleScale] agar
/// terlihat setara dengan radius [r] pada RoundedRectangleBorder.
const double _squircleScale = 1.7;

ShapeBorder squircle(double r, {BorderSide side = BorderSide.none}) =>
    ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(r * _squircleScale),
      side: side,
    );

/// Lebar maksimum isi di tablet / layar lebar.
const double kContentMaxWidth = 720;

/// Palet warna yang dapat dipilih pengguna; tiap palet punya varian terang/gelap.
class ThemePalette {
  final String id;
  final String label;
  final Color lightPrimary;
  final Color darkPrimary;
  final Color lightAccent;
  final Color darkAccent;

  const ThemePalette({
    required this.id,
    required this.label,
    required this.lightPrimary,
    required this.darkPrimary,
    required this.lightAccent,
    required this.darkAccent,
  });

  static const all = <ThemePalette>[
    ThemePalette(id: 'orange', label: 'WRT Oranye', lightPrimary: Color(0xFFF26B0F), darkPrimary: Color(0xFFFF8A1F), lightAccent: Color(0xFF00A5BD), darkAccent: Color(0xFF7DF0FF)),
    ThemePalette(id: 'aqua', label: 'Aqua', lightPrimary: Color(0xFF007C88), darkPrimary: Color(0xFF63DDEB), lightAccent: Color(0xFFFF7900), darkAccent: Color(0xFFFFB36A)),
    ThemePalette(id: 'violet', label: 'Violet', lightPrimary: Color(0xFF6946B8), darkPrimary: Color(0xFFB7A3FF), lightAccent: Color(0xFF008A9B), darkAccent: Color(0xFF62D8E5)),
    ThemePalette(id: 'forest', label: 'Hutan', lightPrimary: Color(0xFF08724E), darkPrimary: Color(0xFF5AD8A7), lightAccent: Color(0xFF345EA8), darkAccent: Color(0xFF91B9FF)),
    ThemePalette(id: 'rose', label: 'Rose', lightPrimary: Color(0xFFB62E5B), darkPrimary: Color(0xFFFF82AB), lightAccent: Color(0xFF7550B5), darkAccent: Color(0xFFC0A8FF)),
    ThemePalette(id: 'ocean', label: 'Samudra', lightPrimary: Color(0xFF1E63B5), darkPrimary: Color(0xFF78B4FF), lightAccent: Color(0xFF008F91), darkAccent: Color(0xFF5DDED4)),
    ThemePalette(id: 'amber', label: 'Amber', lightPrimary: Color(0xFFA46000), darkPrimary: Color(0xFFFFC35D), lightAccent: Color(0xFF7C46A4), darkAccent: Color(0xFFD1A0EF)),
  ];

  Color primary(Brightness b) => b == Brightness.dark ? darkPrimary : lightPrimary;
  Color accent(Brightness b) => b == Brightness.dark ? darkAccent : lightAccent;
}

ThemePalette themePaletteById(String id) => ThemePalette.all.firstWhere(
      (p) => p.id == id,
      orElse: () => ThemePalette.all.first,
    );

double _contrastRatio(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  final lighter = x > y ? x : y;
  final darker = x < y ? x : y;
  return (lighter + 0.05) / (darker + 0.05);
}

Color _onColor(Color background) {
  final black = const Color(0xFF111111);
  final white = Colors.white;
  return _contrastRatio(background, black) >= _contrastRatio(background, white)
      ? black
      : white;
}

/// Skema warna fleksibel; tanpa [accent] mempertahankan palet WRT oranye-cyan.
ColorScheme wrtColorScheme(Color seed, Brightness brightness, {Color? accent}) {
  final dark = brightness == Brightness.dark;
  final base = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  final second = accent ?? (dark ? const Color(0xFF22E0F5) : const Color(0xFF00A5BD));
  final primaryContainer = Color.lerp(seed, dark ? Colors.black : Colors.white, dark ? 0.72 : 0.86)!;
  final accentContainer = Color.lerp(second, dark ? Colors.black : Colors.white, dark ? 0.72 : 0.86)!;
  return base.copyWith(
    primary: seed,
    onPrimary: _onColor(seed),
    primaryContainer: primaryContainer,
    onPrimaryContainer: _onColor(primaryContainer),
    secondary: second,
    onSecondary: _onColor(second),
    secondaryContainer: accentContainer,
    onSecondaryContainer: _onColor(accentContainer),
    tertiary: accent ?? (dark ? const Color(0xFF7DF0FF) : const Color(0xFF007C91)),
    onTertiary: _onColor(accent ?? (dark ? const Color(0xFF7DF0FF) : const Color(0xFF007C91))),
    tertiaryContainer: accentContainer,
    onTertiaryContainer: _onColor(accentContainer),
    surface: dark ? const Color(0xFF0A0A0D) : const Color(0xFFFFFCF9),
    onSurface: dark ? const Color(0xFFF5F5F7) : const Color(0xFF111111),
    surfaceContainerLowest: dark ? const Color(0xFF050507) : const Color(0xFFFFFFFF),
    surfaceContainerLow: dark ? const Color(0xFF101014) : const Color(0xFFFAF6F2),
    surfaceContainer: dark ? const Color(0xFF14141A) : const Color(0xFFF4F0EC),
    surfaceContainerHigh: dark ? const Color(0xFF1B1B22) : const Color(0xFFEEE9E4),
    surfaceContainerHighest: dark ? const Color(0xFF23232B) : const Color(0xFFE8E3DD),
    onSurfaceVariant: dark ? const Color(0xFFB8B8C2) : const Color(0xFF4A4A52),
    outline: dark ? const Color(0xFF6E6E7A) : const Color(0xFF8A8A94),
    outlineVariant: dark ? const Color(0xFF2E2E38) : const Color(0xFFDAD4CE),
    inverseSurface: dark ? const Color(0xFFF5F5F7) : const Color(0xFF16161A),
    onInverseSurface: dark ? const Color(0xFF111111) : const Color(0xFFF5F5F7),
    surfaceTint: Colors.transparent,
  );
}

/// Tema seragam: tombol berbentuk pil setinggi 52 dengan teks 16 tebal dan
/// bayangan berpendar warna utama, kolom isian berlatar lembut dengan garis
/// tipis yang menyala saat difokus, target sentuh minimal 48 dp (termasuk
/// tombol ikon) supaya mudah ditekan oleh semua pengguna.
ThemeData buildAppTheme(Color seed, Brightness brightness, {Color? accent}) {
  final dark = brightness == Brightness.dark;
  final scheme = wrtColorScheme(seed, brightness, accent: accent);
  const pill = StadiumBorder();
  final control = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppRadius.control),
  );
  const label = TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.3, fontSize: 16);
  const btnPad = EdgeInsets.symmetric(horizontal: 24, vertical: 12);

  OutlineInputBorder field(Color c, double w) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide(color: c, width: w),
      );
  Color fieldIcon(Set<WidgetState> st) => st.contains(WidgetState.error)
      ? scheme.error
      : st.contains(WidgetState.focused)
          ? scheme.primary
          : scheme.onSurfaceVariant;

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    // Kaca: permukaan tembus pandang dengan garis tepi tipis. Latar scaffold
    // sengaja tetap buram agar perpindahan halaman tidak menampakkan halaman lama.
    cardTheme: CardThemeData(
      color: dark
          ? Colors.white.withValues(alpha: 0.07)
          : Colors.white.withValues(alpha: 0.72),
      elevation: dark ? 0 : 2,
      shadowColor: scheme.primary.withValues(alpha: 0.20),
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: squircle(
        AppRadius.card + 4,
        side: BorderSide(
          color: dark
              ? Colors.white.withValues(alpha: 0.14)
              : scheme.outlineVariant.withValues(alpha: 0.8),
        ),
      ),
    ),
    // Umpan balik sentuh yang lembut (iOS): sorotan tipis, riak berwarna tema.
    splashColor: scheme.primary.withValues(alpha: 0.10),
    highlightColor: scheme.primary.withValues(alpha: 0.05),
    dialogTheme: DialogThemeData(
      backgroundColor: dark ? const Color(0xE6141419) : const Color(0xF2FFFFFF),
      surfaceTintColor: Colors.transparent,
      shape: squircle(
        24,
        side: BorderSide(
          color: dark ? Colors.white.withValues(alpha: 0.14) : scheme.outlineVariant,
        ),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? const Color(0xF00A0A0D) : const Color(0xF0FFFCF9),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: scheme.primary.withValues(alpha: dark ? 0.30 : 0.22),
      iconTheme: WidgetStateProperty.resolveWith((st) => IconThemeData(
            color: st.contains(WidgetState.selected)
                ? (dark ? scheme.primary : scheme.onSurface)
                : scheme.onSurfaceVariant,
          )),
      labelTextStyle: WidgetStateProperty.resolveWith((st) => TextStyle(
            fontSize: 12,
            fontWeight: st.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: st.contains(WidgetState.selected)
                ? scheme.onSurface
                : scheme.onSurfaceVariant,
          )),
    ),
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeSlideTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: FadeSlideTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: FadeSlideTransitionsBuilder(),
      },
    ),
    // Kolom isian: latar lembut, garis tipis, menyala saat difokus. Garis
    // enabled/focused/error di sini juga menggantikan OutlineInputBorder()
    // polos yang dipasang langsung di tiap layar.
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark
          ? Colors.white.withValues(alpha: 0.06)
          : Colors.black.withValues(alpha: 0.04),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: field(scheme.outlineVariant, 1),
      enabledBorder: field(scheme.outlineVariant.withValues(alpha: 0.7), 1),
      focusedBorder: field(scheme.primary, 2),
      errorBorder: field(scheme.error, 1.4),
      focusedErrorBorder: field(scheme.error, 2),
      disabledBorder: field(scheme.outlineVariant.withValues(alpha: 0.3), 1),
      hintStyle: TextStyle(color: scheme.onSurfaceVariant.withValues(alpha: 0.7)),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith((st) => TextStyle(
            fontWeight: FontWeight.w600,
            color: st.contains(WidgetState.error)
                ? scheme.error
                : st.contains(WidgetState.focused)
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
          )),
      prefixIconColor: WidgetStateColor.resolveWith(fieldIcon),
      suffixIconColor: WidgetStateColor.resolveWith(fieldIcon),
    ),
    appBarTheme: AppBarTheme(
      centerTitle: false,
      scrolledUnderElevation: 0,
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
    ),
    // Tombol pil dengan cahaya lembut di bawahnya; menekan = cahaya mengecil.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: pill,
        textStyle: label,
        padding: btnPad,
        animationDuration: const Duration(milliseconds: 180),
      ).copyWith(
        elevation: WidgetStateProperty.resolveWith((st) =>
            st.contains(WidgetState.disabled)
                ? 0.0
                : st.contains(WidgetState.pressed)
                    ? 1.0
                    : 6.0),
        shadowColor: WidgetStatePropertyAll(
            scheme.primary.withValues(alpha: dark ? 0.55 : 0.45)),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        // Tepi kaca: garis terang tipis di sekeliling tombol, seperti kilau
        // pantulan di tepi kaca pada tombol iOS.
        side: WidgetStateProperty.resolveWith<BorderSide?>((st) =>
            st.contains(WidgetState.disabled)
                ? null
                : BorderSide(
                    color: Colors.white.withValues(alpha: dark ? 0.20 : 0.38),
                    width: 1,
                  )),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: pill,
        textStyle: label,
        padding: btnPad,
        animationDuration: const Duration(milliseconds: 180),
      ).copyWith(
        side: WidgetStateBorderSide.resolveWith((st) {
          if (st.contains(WidgetState.disabled)) {
            return BorderSide(color: scheme.outlineVariant);
          }
          if (st.contains(WidgetState.pressed) || st.contains(WidgetState.focused)) {
            return BorderSide(color: scheme.primary, width: 2);
          }
          return BorderSide(color: scheme.primary.withValues(alpha: 0.55), width: 1.4);
        }),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: pill,
        textStyle: label,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      extendedTextStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        side: WidgetStatePropertyAll(
            BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.8))),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    ),
    // Warna chip diatur eksplisit dari skema, supaya label selalu kontras
    // dengan latarnya (terpilih maupun tidak) di kedua mode dan semua palet.
    chipTheme: ChipThemeData(
      shape: pill,
      side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      backgroundColor: scheme.surfaceContainerLow,
      selectedColor: scheme.secondaryContainer,
      disabledColor: scheme.surfaceContainer,
      checkmarkColor: scheme.onSecondaryContainer,
      deleteIconColor: scheme.onSurfaceVariant,
      iconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      labelStyle: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: scheme.onSurface,
      ),
      secondaryLabelStyle: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: scheme.onSecondaryContainer,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    ),
    switchTheme: const SwitchThemeData(
      trackOutlineColor: WidgetStatePropertyAll(Colors.transparent),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dark ? const Color(0xEB101015) : const Color(0xF2FFFFFF),
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: dark ? const Color(0xEB101015) : const Color(0xF2FFFFFF),
      clipBehavior: Clip.antiAlias,
      shape: const ContinuousRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28 * _squircleScale)),
      ),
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
