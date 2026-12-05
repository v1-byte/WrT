
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'providers/app_state.dart';
import 'screens/home_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/splash_screen.dart';
import 'services/native_bridge.dart';
import 'theme/app_theme.dart';
import 'widgets/app_lock_gate.dart';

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
    final themeMode = context.watch<AppState>().themeMode;

    return MaterialApp(
      title: 'WRT',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(const Color(0xFF1565C0), Brightness.light),
      darkTheme: buildAppTheme(const Color(0xFF90CAF9), Brightness.dark),
      themeMode: _mapTheme(themeMode),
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
  bool _splashDone = false;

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
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget child;
    if (!_splashDone || _onboardingDone == null) {
      child = SplashScreen(
        key: const ValueKey('splash'),
        onFinished: () => setState(() => _splashDone = true),
      );
    } else if (!_onboardingDone!) {
      child = OnboardingScreen(
        key: const ValueKey('onboarding'),
        onDone: () => setState(() => _onboardingDone = true),
      );
    } else {
      child = const HomeScreen(key: ValueKey('home'));
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: child,
    );
  }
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
