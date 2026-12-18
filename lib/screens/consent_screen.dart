import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/prefs_keys.dart';
import '../widgets/flow_steps.dart';
import '../widgets/fx.dart';
import '../widgets/motion.dart' show motionReduced, Reveal;

/// Kalimat peringatan AI di bagian atas layar persetujuan.
/// "White Rabbit Neo 11.0.01 Extreme" adalah NAMA fitur AI di app ini, bukan
/// klaim bahwa mesinnya berbasis model itu (Kopilot memakai model yang diatur
/// di Pengaturan). Jangan ganti menjadi "berbasis ..."
/// kecuali model bawaan Kopilot benar-benar diganti ke sana.
const String kConsentAiLine =
    'Aplikasi ini telah dipasangi kecerdasan buatan (AI) Kopilot '
    '(White Rabbit Neo 11.0.01 Extreme).';

const String kConsentUsageLine =
    'Gunakan dengan bijak. Jangan dipakai untuk meniru atau menyamar sebagai orang lain, menipu, melanggar hukum atau aturan layanan pihak lain, ataupun hal lain yang tidak diinginkan.';

/// Naikkan bersama `PrefsKeys.consentAccepted` (wrt_consent_vN) bila teks berubah.
const int kConsentVersion = 3;
const String kConsentDate = '13 Desember 2026';

enum _Kind { must, optional, userGrant }

class _Perm {
  final IconData icon;
  final String title;
  final String why;
  final _Kind kind;
  const _Perm(this.icon, this.title, this.why, this.kind);
}

const _required = <_Perm>[
  _Perm(Icons.wifi, 'Internet & status jaringan',
      'Membuka situs, tes proxy/IP, diagnosa jaringan, dan membaca kekuatan sinyal Wi-Fi.',
      _Kind.must),
  _Perm(Icons.apps, 'Daftar aplikasi terpasang',
      'WRT Droid menampilkan aplikasi di ponsel agar bisa Anda buka. Daftar ini diproses di ponsel.',
      _Kind.must),
];

const _optional = <_Perm>[
  _Perm(Icons.layers_outlined, 'Tampil di atas aplikasi lain',
      'Panel status dan tombol AI melayang. Perlu Anda izinkan sendiri di pengaturan Android.',
      _Kind.userGrant),
  _Perm(Icons.location_on_outlined, 'Lokasi & lokasi tiruan',
      'Lokasi asli untuk tombol "lokasi saat ini" dan peta; lokasi tiruan hanya aktif bila Anda memilihnya di Opsi pengembang.',
      _Kind.userGrant),
  _Perm(Icons.accessibility_new, 'Aksesibilitas',
      'Membaca isi layar hanya saat Anda meminta lewat panel AI. Mode Agen (ketuk/geser) hanya jika Anda menyalakannya dan memberi tugas. Nyalakan manual di Pengaturan Aksesibilitas.',
      _Kind.userGrant),
  _Perm(Icons.vpn_lock_outlined, 'VPN lokal',
      'Hanya bila Anda memulainya. Meneruskan lalu lintas lewat proxy atau DNS pilihan Anda; Android menampilkan dialog persetujuannya sendiri.',
      _Kind.optional),
  _Perm(Icons.sync_alt, 'Layanan latar depan & notifikasi',
      'Menjaga overlay, lokasi tiruan, dan VPN lokal tetap berjalan, selalu dengan notifikasi yang terlihat.',
      _Kind.optional),
  _Perm(Icons.fingerprint, 'Biometrik',
      'Kunci aplikasi dengan sidik jari atau wajah bila Anda mengaktifkannya.',
      _Kind.optional),
  _Perm(Icons.system_update_alt, 'Pasang pembaruan & penyimpanan',
      'Mengunduh dan memasang pembaruan WRT atas konfirmasi Anda; menyimpan berkas unduhan/rekaman di Android lama.',
      _Kind.optional),
  _Perm(Icons.battery_saver_outlined, 'Abaikan optimasi baterai',
      'Agar layanan latar tidak dimatikan sistem. Tidak dipakai bila Anda tidak menyalakan layanannya.',
      _Kind.optional),
];

const String _dataAiText =
    'White Rabbit Neo (Kopilot AI) hanya bekerja bila dinyalakan. Pertanyaan Anda, dan isi layar bila Anda mengizinkan baca layar, dikirim ke provider yang Anda pilih di Pengaturan (OpenAI GPT, Groq, Google Gemini, NVIDIA NIM, atau URL Cloudflare Worker/Workers AI). WRT tidak lagi menyertakan API key bawaan; kunci yang Anda masukkan disimpan terenkripsi di perangkat. Permintaan dari overlay Android memakai koneksi perangkat langsung, bukan proxy WRT Web. Worker pihak ketiga dapat memproses data sesuai kebijakan pengelolanya. Jangan minta AI membaca layar yang memuat sandi, data bank, atau pesan pribadi.';

const String _storageText =
    '• Profil identitas dan perangkat, daftar proxy, skenario, dan pengaturan disimpan di ponsel Anda.\n• Kunci API AI disimpan di penyimpanan terenkripsi Android.\n• Riwayat sesi disimpan lokal dan sudah disamarkan: IP disamarkan, koordinat dibulatkan (sekitar 1 km), tanpa alamat situs, kredensial, atau nama profil.\n• Peta tersimpan (cache) dan rekaman halaman, bila Anda menyalakan fitur rekam, disimpan di ponsel.\n• Waktu dan versi persetujuan ini dicatat di ponsel.';

const String _networkText =
    '• Situs yang Anda buka lewat WRT Web menerima koneksi dari ponsel Anda atau dari proxy yang Anda pilih.\n• Tes IP dan kebocoran menghubungi layanan pihak ketiga, misalnya Cloudflare dan ipify, saat Anda menjalankan tes.\n• Peta memuat ubin dari OpenStreetMap.\n• Pemeriksaan pembaruan menghubungi GitHub.\n• AI, bila dinyalakan, menghubungi provider yang Anda pilih, atau Worker yang URL-nya Anda masukkan. Laporan halaman untuk analisis AI tidak menyertakan kueri URL.';

const String _rightsText =
    '• Matikan Kopilot AI kapan saja di Pengaturan → Kopilot AI.\n• Cabut izin kapan saja lewat pengaturan Android (Info aplikasi → Izin); fitur yang bersangkutan berhenti.\n• Hapus profil, peta tersimpan, dan cookie dari dalam aplikasi. Semua data aplikasi bisa dihapus lewat Info aplikasi → Penyimpanan → Hapus data, atau dengan mencopot aplikasi.\n• Baca ulang persetujuan ini di Pengaturan → Privasi & tentang → Persetujuan & izin.';

const String _responsibilityText =
    '• Pakai hanya pada perangkat, akun, dan situs milik Anda, atau yang Anda punya izin untuk mengujinya.\n• Anda bertanggung jawab atas tindakan Anda dan atas kepatuhan pada hukum serta aturan layanan pihak lain.\n• Jawaban AI bisa keliru. Periksa sebelum dipakai, awasi Mode Agen, dan jangan biarkan AI menjalankan langkah sensitif (pembayaran, kirim, hapus) tanpa Anda periksa.\n• Aplikasi diberikan apa adanya, tanpa jaminan. Perlindungan tidak bersifat mutlak, dan pembuat tidak bertanggung jawab atas kerugian akibat penyalahgunaan atau kesalahan konfigurasi.';

const String _limitsText =
    '• Perlindungan berlapis: proxy, DNS, VPN lokal, dan lokasi tiruan aktif sesuai pilihan yang Anda nyalakan.\n• Cakupan: sesi di dalam WRT; seluruh ponsel hanya bila VPN lokal Anda nyalakan.\n• Hasil perlindungan bergantung pada proxy dan jaringan yang Anda pilih.';

String _kindLabel(_Kind k) => switch (k) {
      _Kind.must => 'Wajib',
      _Kind.optional => 'Opsional',
      _Kind.userGrant => 'Atas izin Anda',
    };

/// Seluruh teks persetujuan sebagai teks biasa (untuk Salin/Bagikan).
String consentPlainText() {
  final b = StringBuffer()
    ..writeln('WARNING')
    ..writeln(kConsentAiLine)
    ..writeln(kConsentUsageLine)
    ..writeln()
    ..writeln('IZIN WAJIB');
  for (final p in _required) {
    b.writeln('- ${p.title}: ${p.why}');
  }
  b
    ..writeln()
    ..writeln('IZIN OPSIONAL DAN ATAS IZIN ANDA');
  for (final p in _optional) {
    b.writeln('- ${p.title} [${_kindLabel(p.kind)}]: ${p.why}');
  }
  b
    ..writeln()
    ..writeln('DATA DAN AI')
    ..writeln(_dataAiText)
    ..writeln()
    ..writeln('DATA DI PONSEL ANDA')
    ..writeln(_storageText)
    ..writeln()
    ..writeln('KONEKSI KE LAYANAN LUAR')
    ..writeln(_networkText)
    ..writeln()
    ..writeln('KENDALI ANDA')
    ..writeln(_rightsText)
    ..writeln()
    ..writeln('TANGGUNG JAWAB DAN JAMINAN')
    ..writeln(_responsibilityText)
    ..writeln()
    ..writeln('BATAS')
    ..writeln(_limitsText)
    ..writeln()
    ..write('Versi persetujuan $kConsentVersion, $kConsentDate');
  return b.toString();
}

/// Layar persetujuan: peringatan, penjelasan izin (bagian bisa dilipat),
/// dua kotak centang. Tombol lanjut aktif setelah teks digulir sampai bawah
/// dan kedua kotak dicentang. Dengan [readOnly] hanya untuk dibaca ulang dari
/// Pengaturan (tanpa centang dan tanpa langkah).
class ConsentScreen extends StatefulWidget {
  final VoidCallback? onAccepted;
  final bool readOnly;
  const ConsentScreen({super.key, this.onAccepted, this.readOnly = false});

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  final _scroll = ScrollController();
  bool _atEnd = false;
  bool _read = false;
  bool _responsible = false;
  bool _saving = false;

  bool get _ready => _atEnd && _read && _responsible && !_saving;

  @override
  void initState() {
    super.initState();
    if (widget.readOnly) _atEnd = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _recheck());
  }

  void _recheck() {
    if (!mounted || !_scroll.hasClients) return;
    final p = _scroll.position;
    _setAtEnd(p.maxScrollExtent - p.pixels < 24);
  }

  void _setAtEnd(bool v) {
    if (!v || _atEnd) return;
    void apply() {
      if (mounted && !_atEnd) setState(() => _atEnd = true);
    }

    // Notifikasi ukuran bisa datang saat layout; tunda ke setelah frame.
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      apply();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => apply());
    }
  }

  bool _onMetrics(ScrollMetrics m) {
    if (m.extentAfter < 24) _setAtEnd(true);
    return false;
  }

  Future<void> _accept() async {
    if (!_ready) return;
    setState(() => _saving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(PrefsKeys.consentAccepted, true);
      await prefs.setString(
          PrefsKeys.consentAt, DateTime.now().toUtc().toIso8601String());
    } catch (_) {}
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    widget.onAccepted?.call();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: consentPlainText()));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Teks persetujuan disalin')));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ro = widget.readOnly;
    return Scaffold(
      appBar: ro
          ? AppBar(title: const Text('Persetujuan & izin'))
          : null,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                if (!ro)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 14, 24, 6),
                    child: FlowSteps(current: 0),
                  ),
                Expanded(
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (n) => _onMetrics(n.metrics),
                    child: NotificationListener<ScrollMetricsNotification>(
                      onNotification: (n) => _onMetrics(n.metrics),
                      child: ListView(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                        children: _stagger([
                          _WarningCard(scheme: scheme, theme: theme),
                          const SizedBox(height: 16),
                          _Section(
                            title: 'Izin wajib',
                            count: _required.length,
                            initiallyOpen: true,
                            children: [for (final p in _required) _PermTile(p)],
                          ),
                          const SizedBox(height: 10),
                          _Section(
                            title: 'Izin opsional & atas izin Anda',
                            count: _optional.length,
                            hint:
                                'Tidak aktif sebelum Anda sendiri mengizinkannya di pengaturan Android.',
                            children: [for (final p in _optional) _PermTile(p)],
                          ),
                          const SizedBox(height: 10),
                          const _Section(
                            title: 'Data & AI',
                            children: [_BodyText(_dataAiText)],
                          ),
                          const SizedBox(height: 10),
                          const _Section(
                            title: 'Data di ponsel Anda',
                            children: [_BodyText(_storageText)],
                          ),
                          const SizedBox(height: 10),
                          const _Section(
                            title: 'Koneksi ke layanan luar',
                            children: [_BodyText(_networkText)],
                          ),
                          const SizedBox(height: 10),
                          const _Section(
                            title: 'Kendali Anda',
                            children: [_BodyText(_rightsText)],
                          ),
                          const SizedBox(height: 10),
                          const _Section(
                            title: 'Tanggung jawab & jaminan',
                            children: [_BodyText(_responsibilityText)],
                          ),
                          const SizedBox(height: 10),
                          const _Section(
                            title: 'Batas aplikasi',
                            children: [_BodyText(_limitsText)],
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Versi persetujuan $kConsentVersion · $kConsentDate',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurface
                                        .withValues(alpha: 0.6),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Salin teks',
                                icon: const Icon(Icons.copy_outlined, size: 20),
                                onPressed: _copy,
                              ),
                              IconButton(
                                tooltip: 'Bagikan teks',
                                icon: const Icon(Icons.share_outlined, size: 20),
                                onPressed: () => Share.share(
                                  consentPlainText(),
                                  subject: 'Persetujuan dan izin WRT',
                                ),
                              ),
                            ],
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                  child: ro ? _readOnlyBar(context) : _consentBar(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Tiga butir pertama (yang langsung terlihat) muncul bertahap; sisanya
  /// tampil biasa supaya tidak memutar ulang animasi saat digulir kembali.
  List<Widget> _stagger(List<Widget> items) {
    final out = <Widget>[];
    var n = 0;
    for (final w in items) {
      if (w is SizedBox || n >= 3) {
        out.add(w);
      } else {
        out.add(Reveal(index: n++, child: w));
      }
    }
    return out;
  }

  Widget _readOnlyBar(BuildContext context) => SizedBox(
        width: double.infinity,
        height: 50,
        child: FilledButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('Tutup'),
        ),
      );

  Widget _consentBar(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final boxesOn = _atEnd && !_saving;
    return Column(
      children: [
        AnimatedSwitcher(
          duration: motionReduced(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          child: _atEnd
              ? const SizedBox.shrink(key: ValueKey('hint-off'))
              : Padding(
                  key: const ValueKey('hint-on'),
                  padding: const EdgeInsets.only(top: 4, bottom: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.keyboard_double_arrow_down,
                          size: 16, color: scheme.primary),
                      const SizedBox(width: 6),
                      Text('Gulir sampai bawah untuk melanjutkan',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: scheme.primary)),
                    ],
                  ),
                ),
        ),
        CheckboxListTile(
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          value: _read,
          onChanged: boxesOn
              ? (v) {
                  HapticFeedback.selectionClick();
                  setState(() => _read = v ?? false);
                }
              : null,
          title: const Text(
              'Saya sudah membaca penjelasan izin, data, dan AI di atas.'),
        ),
        CheckboxListTile(
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          value: _responsible,
          onChanged: boxesOn
              ? (v) {
                  HapticFeedback.selectionClick();
                  setState(() => _responsible = v ?? false);
                }
              : null,
          title: const Text(
              'Saya akan memakai WRT dengan bijak dan tidak untuk meniru, menipu, atau merugikan orang lain.'),
        ),
        const SizedBox(height: 8),
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: _ready && !motionReduced(context)
                ? [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: 0.35),
                      blurRadius: 18,
                    ),
                  ]
                : const [],
          ),
          child: SizedBox(
            width: double.infinity,
            height: 52,
            child: ShineSweep(
              active: _ready,
              child: FilledButton(
                onPressed: _ready ? _accept : null,
                child: const Text('Setuju dan lanjutkan'),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () => SystemNavigator.pop(),
          style: TextButton.styleFrom(
            foregroundColor: scheme.onSurface.withValues(alpha: 0.6),
            textStyle: theme.textTheme.bodySmall,
            minimumSize: const Size(0, 36),
          ),
          child: const Text('Tidak setuju, keluar'),
        ),
      ],
    );
  }
}

class _WarningCard extends StatelessWidget {
  final ColorScheme scheme;
  final ThemeData theme;
  const _WarningCard({required this.scheme, required this.theme});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.errorContainer.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: scheme.error.withValues(alpha: 0.6)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Breathing(
                child: Icon(Icons.gpp_maybe_outlined,
                    color: scheme.error, size: 30),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('WARNING',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: scheme.error,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.4,
                        )),
                    const SizedBox(height: 6),
                    Text(kConsentAiLine,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    Text(kConsentUsageLine,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurface.withValues(alpha: 0.75),
                        )),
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

/// Bagian yang bisa dilipat, berjudul, dengan jumlah butir dan petunjuk opsional.
class _Section extends StatefulWidget {
  final String title;
  final int? count;
  final String? hint;
  final bool initiallyOpen;
  final List<Widget> children;

  const _Section({
    required this.title,
    required this.children,
    this.count,
    this.hint,
    this.initiallyOpen = false,
  });

  @override
  State<_Section> createState() => _SectionState();
}

class _SectionState extends State<_Section> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dur = motionReduced(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _open,
            label: widget.title,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: ExcludeSemantics(
                        child: Text(widget.title,
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                    ),
                    if (widget.count != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Text('${widget.count}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSurface.withValues(alpha: 0.6),
                            )),
                      ),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: dur,
                      child: const Icon(Icons.expand_more),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: dur,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _open
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (widget.hint != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(widget.hint!,
                                style: theme.textTheme.bodySmall),
                          ),
                        ...widget.children,
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _BodyText extends StatelessWidget {
  final String text;
  const _BodyText(this.text);

  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.bodyMedium);
}

class _PermTile extends StatelessWidget {
  final _Perm p;
  const _PermTile(this.p);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (bg, fg) = switch (p.kind) {
      _Kind.must => (scheme.primaryContainer, scheme.onPrimaryContainer),
      _Kind.userGrant => (
          scheme.tertiaryContainer,
          scheme.onTertiaryContainer
        ),
      _Kind.optional => (
          scheme.surfaceContainerHighest,
          scheme.onSurfaceVariant
        ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(p.icon, color: scheme.primary, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(p.title,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600)),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        child: Text(_kindLabel(p.kind),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: fg,
                              fontWeight: FontWeight.w700,
                            )),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(p.why, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
