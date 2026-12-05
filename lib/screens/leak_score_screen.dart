import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import '../providers/app_state.dart';
import '../services/leak_check.dart';
import '../services/leak_probe.dart';
import '../services/session_history.dart';
import '../theme/app_theme.dart';
import '../utils/app_version.dart';
import '../widgets/adaptive.dart';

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

  Future<void> _run() async {
    final app = context.read<AppState>();
    setState(() {
      _running = true;
      _error = null;
      _step = 'Menyiapkan…';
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
        if (mounted) setState(() => _step = s);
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
            const LinearProgressIndicator(),
            const SizedBox(height: AppSpace.m),
            Semantics(liveRegion: true, child: Text(_step)),
          ],
        ),
      );

  List<Widget> _result(ThemeData theme, LeakReport r) => [
        Center(child: ScoreRing(score: r.score, grade: r.grade)),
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
          _CheckTile(check: c),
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
    return Semantics(
      label: 'Skor kebocoran $score dari 100, nilai $grade',
      child: ExcludeSemantics(
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: size,
                height: size,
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

class _CheckTile extends StatelessWidget {
  final LeakCheck check;
  const _CheckTile({required this.check});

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
                    Text(check.detail, style: theme.textTheme.bodyMedium),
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
