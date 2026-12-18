import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../services/app_lock.dart';

/// Membungkus seluruh app: menutup isi dengan layar kunci saat kunci aplikasi
/// aktif (saat dibuka dan saat kembali dari latar belakang melewati jeda).
/// Isi tetap hidup di bawahnya (Offstage) sehingga sesi WebView tidak hilang.
class AppLockGate extends StatefulWidget {
  final Widget child;
  final Authenticator? authenticator;

  const AppLockGate({super.key, required this.child, this.authenticator});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  late final Authenticator _auth = widget.authenticator ?? LocalAuthenticator();
  bool _decided = false; // keputusan awal setelah AppState siap
  bool _locked = false;
  bool _prompting = false;
  bool _unavailable = false;
  String? _message;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = context.read<AppState>();
    if (!_decided && app.ready) {
      _decided = true;
      if (app.appLockEnabled) {
        _locked = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _prompt());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (LockSuppress.active) {
      _pausedAt = null;
      return;
    }
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _pausedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final app = context.read<AppState>();
      final relock = shouldRelock(
        enabled: app.appLockEnabled,
        pausedAt: _pausedAt,
        now: DateTime.now(),
        graceSeconds: app.lockGraceSec,
      );
      _pausedAt = null;
      if (relock && !_locked) {
        setState(() {
          _locked = true;
          _message = null;
        });
        _prompt();
      }
    }
  }

  Future<void> _prompt() async {
    if (_prompting || !mounted) return;
    _prompting = true;
    try {
      if (!await _auth.isAvailable()) {
        if (mounted) setState(() => _unavailable = true);
        return;
      }
      final out = await _auth.authenticate('Buka kunci WRT');
      if (!mounted) return;
      setState(() {
        switch (out) {
          case AuthOutcome.success:
            _locked = false;
            _unavailable = false;
            _message = null;
          case AuthOutcome.unavailable:
            _unavailable = true;
          case AuthOutcome.cancelled:
            _message = 'Kunci belum dibuka.';
          case AuthOutcome.failed:
            _message = 'Autentikasi gagal. Coba lagi.';
        }
      });
    } finally {
      _prompting = false;
    }
  }

  Future<void> _disableLock() async {
    await context.read<AppState>().setAppLockEnabled(false);
    if (mounted) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    // Kunci dimatikan dari Pengaturan saat app terbuka.
    final cover = !app.ready || (_locked && app.appLockEnabled);
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(offstage: cover && app.ready, child: widget.child),
        if (cover && app.ready)
          Positioned.fill(
            child: LockScreen(
              message: _message,
              unavailable: _unavailable,
              onUnlock: _prompt,
              onDisable: _disableLock,
            ),
          ),
      ],
    );
  }
}

class LockScreen extends StatelessWidget {
  final String? message;
  final bool unavailable;
  final VoidCallback onUnlock;
  final VoidCallback onDisable;

  const LockScreen({
    super.key,
    this.message,
    this.unavailable = false,
    required this.onUnlock,
    required this.onDisable,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/wrt_logo.png',
                    width: 72,
                    height: 72,
                    color: theme.colorScheme.onSurface,
                    colorBlendMode: BlendMode.srcIn,
                    semanticLabel: 'Logo WRT',
                   filterQuality: FilterQuality.high,
),
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: Text('WRT terkunci', style: theme.textTheme.headlineSmall),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    unavailable
                        ? 'Perangkat ini tidak punya kunci layar atau biometrik yang '
                            'bisa dipakai, jadi kunci aplikasi tidak bisa ditegakkan.'
                        : 'Buka dengan sidik jari, wajah, atau PIN perangkat.',
                    textAlign: TextAlign.center,
                  ),
                  if (message != null) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(message!, style: TextStyle(color: theme.colorScheme.error)),
                    ),
                  ],
                  const SizedBox(height: 24),
                  if (!unavailable)
                    FilledButton.icon(
                      onPressed: onUnlock,
                      icon: const Icon(Icons.fingerprint),
                      label: const Text('Buka kunci'),
                    )
                  else
                    OutlinedButton(
                      onPressed: onDisable,
                      child: const Text('Nonaktifkan kunci aplikasi'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
