
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'providers/app_state.dart';
import 'screens/consent_screen.dart';
import 'screens/engine_preload_screen.dart';
import 'screens/home_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/splash_screen.dart';
import 'services/native_bridge.dart';
import 'services/prefs_keys.dart';
import 'theme/app_theme.dart';
import 'widgets/app_lock_gate.dart';
import 'widgets/logo_flight.dart';
import 'widgets/motion.dart' show motionReduced;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
  ));
  runApp(const WrtApp());
}

class WrtApp extends StatelessWidget {
  const WrtApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AppState()..init(),
      child: const _MaterialRoot(),
    );
  }
}

class _MaterialRoot extends StatelessWidget {
  const _MaterialRoot();

  ThemeMode _mapTheme(String m) {
    switch (m) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final themeMode = state.themeMode;
    final palette = themePaletteById(state.themePalette);

    return MaterialApp(
      title: 'WRT',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(
        palette.primary(Brightness.light),
        Brightness.light,
        accent: palette.accent(Brightness.light),
      ),
      darkTheme: buildAppTheme(
        palette.primary(Brightness.dark),
        Brightness.dark,
        accent: palette.accent(Brightness.dark),
      ),
      themeMode: _mapTheme(themeMode),
      scrollBehavior: const _SmoothScrollBehavior(),
      builder: (context, child) => _AdaptiveOrientation(
        child: AppLockGate(child: child ?? const SizedBox.shrink()),
      ),
      home: const _Root(),
    );
  }
}

class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  bool? _onboardingDone;
  bool? _consentDone;
  bool _splashDone = false;

  /// Benar tepat setelah pengguna menyetujui: tampilkan pra-muat engine 15 detik sekali.
  bool _needPreload = false;

  /// Kotak logo splash saat diserahkan; bukan null = logo terbang ke banner.
  Rect? _flightFrom;

  @override
  void initState() {
    super.initState();
    _checkOnboarding();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initShare());
  }

  /// URL dari Share / tautan http(s) yang dibuka dengan WRT.
  Future<void> _initShare() async {
    if (!mounted) return;
    final state = context.read<AppState>();
    NativeBridge.onSharedUrl = state.setPendingSharedUrl;
    final u = await NativeBridge.getInitialSharedUrl();
    if (u != null && u.isNotEmpty) state.setPendingSharedUrl(u);
  }

  Future<void> _checkOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _onboardingDone = prefs.getBool('wrt_onboarding_done') ?? false;
      _consentDone = prefs.getBool(PrefsKeys.consentAccepted) ?? false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget child;
    if (!_splashDone || _onboardingDone == null || _consentDone == null) {
      child = SplashScreen(
        key: const ValueKey('splash'),
        readyLabel:
            _consentDone == false ? 'Menunggu persetujuan' : 'Engine siap',
        onLogoHandoff: (r) {
          // Hanya terbang bila layar utama yang akan tampil (bukan persetujuan/onboarding).
          if (_onboardingDone == true && _consentDone == true) _flightFrom = r;
        },
        onFinished: () => setState(() => _splashDone = true),
      );
    } else if (!_consentDone!) {
      child = ConsentScreen(
        key: const ValueKey('consent'),
        onAccepted: () => setState(() {
          _consentDone = true;
          _needPreload = true;
        }),
      );
    } else if (_needPreload) {
      child = EnginePreloadScreen(
        key: const ValueKey('preload'),
        loadApps: () => context.read<AppState>().refreshApps(),
        onReady: () => setState(() => _needPreload = false),
      );
    } else if (!_onboardingDone!) {
      child = OnboardingScreen(
        key: const ValueKey('onboarding'),
        onDone: () => setState(() => _onboardingDone = true),
      );
    } else {
      child = const HomeScreen(key: ValueKey('home'));
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedSwitcher(
          duration: motionReduced(context)
              ? Duration.zero
              : const Duration(milliseconds: 400),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          // Fade dengan sedikit zoom, supaya pindah layar (splash, persetujuan,
          // pra-muat, utama) terasa bersambung dan bukan sekadar pudar.
          transitionBuilder: (w, a) => FadeTransition(
            opacity: a,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.985, end: 1.0).animate(a),
              child: w,
            ),
          ),
          child: child,
        ),
        if (_splashDone && _flightFrom != null)
          Positioned.fill(
            child: LogoFlightOverlay(
              from: _flightFrom!,
              onDone: () => setState(() => _flightFrom = null),
            ),
          ),
      ],
    );
  }
}

/// Gulir ala iOS: fisika memantul di ujung daftar dan tanpa kilau biru
/// overscroll bawaan Android. Hanya mengubah rasa gulir, bukan isi atau menu.
class _SmoothScrollBehavior extends MaterialScrollBehavior {
  const _SmoothScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics();

  @override
  Widget buildOverscrollIndicator(
          BuildContext context, Widget child, ScrollableDetails details) =>
      child;
}

/// Ponsel: potret saja. Tablet (sisi terpendek >= 600 dp): semua orientasi.
class _AdaptiveOrientation extends StatefulWidget {
  final Widget child;
  const _AdaptiveOrientation({required this.child});

  @override
  State<_AdaptiveOrientation> createState() => _AdaptiveOrientationState();
}

class _AdaptiveOrientationState extends State<_AdaptiveOrientation> {
  bool? _tablet;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tablet = MediaQuery.sizeOf(context).shortestSide >= 600;
    if (tablet == _tablet) return;
    _tablet = tablet;
    SystemChrome.setPreferredOrientations(tablet
        ? DeviceOrientation.values
        : const [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
