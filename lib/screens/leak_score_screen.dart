import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import '../models/identity_profile.dart';
import '../providers/app_state.dart';
import '../services/leak_check.dart';
import '../services/leak_probe.dart';
import '../services/session_history.dart';
import '../theme/app_theme.dart';
import '../utils/app_version.dart';
import '../widgets/adaptive.dart';
import '../widgets/radar_scan.dart';
import '../widgets/scramble_text.dart';
import '../widgets/shield_badge.dart';
import 'location_screen.dart';
import 'network_setup_screen.dart';
import 'profile_edit_screen.dart';
import 'proxy_manager_screen.dart';

/// Skor kebocoran: satu tombol memeriksa IP, DNS, WebRTC, zona waktu, bahasa,
/// dan geolokasi pada konfigurasi WRT Web yang aktif, lalu memberi skor,
/// saran, dan laporan yang bisa dibagikan.
class LeakScoreScreen extends StatefulWidget {
  const LeakScoreScreen({super.key});

  @override
  State<LeakScoreScreen> createState() => _LeakScoreScreenState();
}

class _LeakScoreScreenState extends State<LeakScoreScreen> {
  bool _running = false;
  String _step = '';
  String? _error;
  LeakReport? _report;

  /// Langkah pemeriksaan yang sudah lewat; tiap langkah jadi satu titik di radar.
  final List<String> _stepLog = [];

  static const _titles = {
    'ip': 'IP',
    'webrtc': 'WebRTC',
    'dns': 'DNS',
    'geo': 'Geolokasi',
    'timezone': 'Zona waktu',
    'language': 'Bahasa',
  };

  /// Tombol Perbaiki: membuka layar yang mengubah pemeriksaan [id].
  /// Setelah kembali, pengguna diminta memeriksa ulang (hasil lama tidak diubah).
  Future<void> _fix(String id) async {
    final app = context.read<AppState>();
    Widget? page;
    switch (id) {
      case 'ip':
        page = const ProxyManagerScreen();
      case 'dns':
        page = const NetworkSetupScreen();
      case 'geo':
        page = const LocationScreen();
      case 'webrtc':
      case 'timezone':
      case 'language':
        final IdentityProfile? p = app.activeProfile;
        if (p == null) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Pilih profil identitas aktif di Pengaturan dulu.')));
          return;
        }
        page = ProfileEditScreen(profile: p);
    }
    if (page == null) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page!));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
          content: Text('Setelah mengubah pengaturan, ketuk Periksa ulang.')));
  }

  Future<void> _run() async {
    final app = context.read<AppState>();
    setState(() {
      _running = true;
      _error = null;
      _step = 'Menyiapkan…';
      _stepLog
        ..clear()
        ..add('Menyiapkan…');
    });
    try {
      final web = app.effectiveWebSession();
      final cfg = LeakProbeConfig(
        profile: web.profile,
        location: web.location,
        proxies: app.proxies,
        credentials: await app.proxyCredentialsMap(),
        failover: app.proxyFailover,
      );
      final inputs = await runLeakProbe(cfg, onStep: (s) {
        if (mounted) {
          setState(() {
            _step = s;
            if (_stepLog.length < 16) _stepLog.add(s);
          });
        }
      });
      final report = evaluateLeaks(inputs);
      final rule = inputs.proxyRule;
      await app.addSession(SessionRecord.fromLeak(
        report,
        id: const Uuid().v4(),
        exitIp: inputs.exit?.ip,
        country: inputs.exit?.country,
        lat: web.location?.lat,
        lng: web.location?.lng,
        proxyUsed: inputs.hasProxy,
        proxyScheme: rule.isEmpty ? null : (rule.contains('://') ? rule.split('://').first : 'http'),
      ));
      if (!mounted) return;
      setState(() => _report = report);
      SemanticsService.announce(
        'Pemeriksaan selesai. Skor ${report.score} dari 100, nilai ${report.grade}.',
        TextDirection.ltr,
      );
    } catch (e) {
      if (mounted) setState(() => _error = 'Pemeriksaan gagal: $e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  String get _text => buildLeakReportText(_report!, appVersion: kAppVersion);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final app = context.watch<AppState>();
    final history = [
      for (final s in app.sessions)
        if (s.kind == SessionKind.check && s.score != null) s,
    ]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    final r = _report;
    return Scaffold(
      appBar: AppBar(title: const Text('Cek keamanan')),
      body: SafeArea(
        child: ContentWidth(
          child: ListView(
            padding: const EdgeInsets.all(AppSpace.m),
            children: [
              if (r == null && !_running) _intro(theme),
              if (_running) _progress(theme),
              if (_error != null && !_running)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.m),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ),
                ),
              if (r != null && !_running) ..._result(theme, r),
              if (!_running) ...[
                const SizedBox(height: AppSpace.m),
                _ScoreHistory(records: history, enabled: app.sessionLogEnabled, titles: _titles),
              ],
              const SizedBox(height: AppSpace.m),
              FilledButton.icon(
                onPressed: _running ? null : _run,
                icon: const Icon(Icons.radar),
                label: Text(r == null ? 'Periksa kebocoran' : 'Periksa ulang'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _intro(ThemeData theme) => AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Seberapa bocor konfigurasi saya?', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpace.s),
            const Text(
              'Satu tombol memeriksa IP, DNS, WebRTC, zona waktu, bahasa, dan '
              'geolokasi sebagaimana dilihat situs yang dibuka lewat WRT Web, '
              'memakai profil, lokasi, dan proxy yang sedang aktif. Pemeriksaan '
              'memakan sekitar 10–30 detik.',
            ),
            const SizedBox(height: AppSpace.s),
            Text(
              'Uji WebRTC mengirim permintaan STUN ke server publik, dan IP asli '
              'diukur sebagai pembanding.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      );

  Widget _progress(ThemeData theme) => AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: RadarScan(
                size: 176,
                color: theme.colorScheme.primary,
                blips: [
                  for (var i = 0; i < _stepLog.length; i++)
                    RadarBlip.seeded(
                      _stepLog[i],
                      i == _stepLog.length - 1
                          ? theme.colorScheme.tertiary
                          : theme.colorScheme.primary,
                      pulse: i == _stepLog.length - 1,
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.m),
            const LinearProgressIndicator(),
            const SizedBox(height: AppSpace.m),
            Semantics(liveRegion: true, child: ScrambleText(_step)),
          ],
        ),
      );

  List<Widget> _result(ThemeData theme, LeakReport r) => [
        Center(child: ScoreRing(score: r.score, grade: r.grade)),
        const SizedBox(height: AppSpace.s),
        _ShieldVerdict(report: r),
        const SizedBox(height: AppSpace.m),
        if (r.capped)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.s),
            child: Text(
              'Skor dibatasi karena ada kebocoran berat (IP atau WebRTC).',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error),
            ),
          ),
        if (r.incomplete)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.s),
            child: Text(
              'Sebagian pemeriksaan tidak terukur; skor memperlakukannya setengah.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        for (final c in r.checks) ...[
          _CheckTile(
            check: c,
            onFix: c.status == LeakStatus.ok ? null : () => _fix(c.id),
          ),
          const SizedBox(height: AppSpace.s),
        ],
        if (r.advice.isNotEmpty) ...[
          const SectionTitle('Saran'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < r.advice.length; i++)
                  Padding(
                    padding: EdgeInsets.only(bottom: i == r.advice.length - 1 ? 0 : AppSpace.s),
                    child: Text('${i + 1}. ${r.advice[i]}'),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpace.m),
        Wrap(
          spacing: AppSpace.s,
          runSpacing: AppSpace.s,
          children: [
            OutlinedButton.icon(
              onPressed: () => Share.share(_text, subject: 'Laporan skor kebocoran WRT'),
              icon: const Icon(Icons.ios_share),
              label: const Text('Bagikan laporan'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _text));
                if (!mounted) return;
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Laporan disalin')));
              },
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Salin laporan'),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.s),
        Text(
          'Laporan hanya memuat IP yang disamarkan dan tanpa koordinat. Hasil '
          'tercatat di Riwayat sesi (lokal).',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ];
}

/// Cincin skor 0–100 dengan nilai huruf; terbaca pembaca layar sebagai satu kalimat.
class ScoreRing extends StatelessWidget {
  final int score;
  final String grade;
  final double size;

  const ScoreRing({super.key, required this.score, required this.grade, this.size = 168});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = gradeColor(context, grade);
    final scaledSize = size * MediaQuery.textScalerOf(context).scale(1);
    return Semantics(
      label: 'Skor kebocoran $score dari 100, nilai $grade',
      child: ExcludeSemantics(
        child: SizedBox(
          width: scaledSize,
          height: scaledSize,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: scaledSize,
                height: scaledSize,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: score / 100),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => CircularProgressIndicator(
                    value: v,
                    strokeWidth: 12,
                    strokeCap: StrokeCap.round,
                    color: color,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$score',
                    style: theme.textTheme.displayMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                  Text('Nilai $grade', style: theme.textTheme.titleMedium),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Perisai + ringkasan satu kalimat di bawah skor.
class _ShieldVerdict extends StatelessWidget {
  final LeakReport report;
  const _ShieldVerdict({required this.report});

  @override
  Widget build(BuildContext context) {
    final leaking =
        report.capped || report.checks.any((c) => c.status == LeakStatus.fail);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ShieldBadge(
          size: 56,
          state: leaking ? ShieldState.leak : ShieldState.active,
        ),
        const SizedBox(width: AppSpace.m),
        Flexible(
          child: Text(
            leaking
                ? 'Ada kebocoran. Lihat temuan di bawah.'
                : 'Konfigurasi terlindungi.',
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
      ],
    );
  }
}

class _CheckTile extends StatelessWidget {
  final LeakCheck check;
  final VoidCallback? onFix;
  const _CheckTile({required this.check, this.onFix});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = leakStatusColor(context, check.status);
    return Semantics(
      container: true,
      label: '${check.title}: ${leakStatusLabel(check.status)}. ${check.detail}',
      child: ExcludeSemantics(
        child: AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(leakStatusIcon(check.status), color: color),
              const SizedBox(width: AppSpace.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpace.s,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(check.title, style: theme.textTheme.titleSmall),
                        Text(
                          leakStatusLabel(check.status),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: color,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.xs),
                    ScrambleText(
                      check.detail,
                      style: theme.textTheme.bodyMedium,
                      animateOnFirstBuild: true,
                      duration: const Duration(milliseconds: 700),
                    ),
                    if (onFix != null && check.advice != null) ...[
                      const SizedBox(height: AppSpace.s),
                      Text(check.advice!, style: theme.textTheme.bodySmall),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: onFix,
                          icon: const Icon(Icons.build_outlined, size: 18),
                          label: const Text('Perbaiki'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Riwayat skor dari Riwayat sesi (jenis "pemeriksaan"). Menampilkan 10 terakhir
/// dan perbandingan dengan pemeriksaan sebelumnya: skor dan pemeriksaan yang berubah.
class _ScoreHistory extends StatelessWidget {
  const _ScoreHistory({required this.records, required this.enabled, required this.titles});
  final List<SessionRecord> records; // terbaru dulu
  final bool enabled;
  final Map<String, String> titles;

  String _two(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final recent = records.take(10).toList().reversed.toList();

    final compare = records.length >= 2
        ? compareLeakChecks(records[0], records[1], titles)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Riwayat skor'),
        if (!enabled)
          Text('Riwayat sesi sedang dimatikan, jadi skor baru tidak disimpan.',
              style: muted),
        if (records.isEmpty)
          Text('Belum ada riwayat. Setiap pemeriksaan disimpan di sini.', style: muted)
        else
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 96,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final r in recent)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text('${r.score}', style: theme.textTheme.labelSmall),
                                const SizedBox(height: 2),
                                Container(
                                  height: 8 + r.score! * 0.6,
                                  decoration: BoxDecoration(
                                    color: gradeColor(context, r.grade ?? 'E'),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${_two(r.startedAt.day)}/${_two(r.startedAt.month)}',
                                  style: theme.textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (compare != null) ...[
                  const SizedBox(height: AppSpace.s),
                  Text(compare, style: theme.textTheme.bodySmall),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
