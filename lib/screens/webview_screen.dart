import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:collection';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../models/identity_profile.dart';
import '../models/saved_location.dart';
import '../providers/app_state.dart';
import '../services/fingerprint_script.dart';
import '../services/ip_guard.dart';
import '../services/native_bridge.dart';
import '../services/network_diagnostics.dart';
import '../services/asset_downloader.dart';
import '../services/offline_package.dart';
import '../services/page_recorder.dart';
import '../services/locale_map.dart';
import '../services/proxy_auth.dart';
import '../services/proxy_resolver.dart';
import '../services/recording_export.dart';
import '../services/session_info.dart';
import '../services/webview_ip_probe.dart' show decodeJsResult;
import '../widgets/session_info_sheet.dart';

class WebViewScreen extends StatefulWidget {
  final String url;
  final IdentityProfile profile;
  final void Function(String url, String? title)? onVisited;
  final bool startDesktopMode;
  final bool clearCookiesOnStart;

  /// Lokasi custom (opsional) yang dipakai sebagai posisi perangkat di web.
  final ActiveLocation? location;

  const WebViewScreen({
    super.key,
    required this.url,
    required this.profile,
    this.onVisited,
    this.startDesktopMode = false,
    this.clearCookiesOnStart = false,
    this.location,
  });

  @override
  State<WebViewScreen> createState() => _WebViewScreenState();
}

class _WebViewScreenState extends State<WebViewScreen> {
  InAppWebViewController? _controller;

  /// Widget WebView baru dibuat setelah pemeriksaan proxy/IP selesai, supaya
  /// skrip dokumen-awal sudah memuat zona waktu, bahasa, dan lokasi final.
  bool _ready = false;
  List<UserScript> _scripts = const [];
  String _initialUa = '';
  String? _defaultUa;

  /// True bila WebView mendukung skrip dokumen-awal asli (berlaku di semua
  /// frame, termasuk iframe, sebelum skrip halaman berjalan). Bila false,
  /// disuntik saat halaman mulai dimuat (lebih lambat, iframe tak tercakup).
  bool _docStart = false;
  ResolvedProxy? _activeProxy;
  bool _failingOver = false;
  final Set<String> _failedProxyIds = {};

  /// Profil yang benar-benar dipakai: profil identitas + Setting profil
  /// (nama perangkat) bila sudah lengkap.
  late IdentityProfile _profile;

  /// True bila Setting profil lengkap, sehingga nama perangkat dan lokasinya
  /// dipakai di semua situs yang dibuka lewat layar ini.
  late final bool _deviceActive;

  /// Lokasi yang dipakai: dari Setting profil bila ada koordinatnya, selain
  /// itu lokasi custom dari layar Lokasi.
  ActiveLocation? _location;

  /// IP kunci sesi ini (lihat [lockIpFor]). Dipakai juga saat failover proxy,
  /// supaya proxy cadangan tetap diuji terhadap IP yang sama.
  String _lockIp = '';
  bool _loading = true;
  double _progress = 0;
  String _title = 'Memuat...';
  String _currentUrl = '';
  bool _desktopMode = false;
  bool _canGoBack = false;
  bool _canGoForward = false;
  String _netLabel = '';
  bool _proxyActive = false;
  String? _blockedReason;

  /// Berapa kali profil sudah disuntik selama pemuatan halaman ini.
  int _fpEarlyTries = 0;
  final PageRecorder _recorder = PageRecorder();
  bool _recBusy = false;
  String? _recStatus;

  static const _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/121.0.0.0 Safari/537.36';

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.url;
    _desktopMode = widget.startDesktopMode;
    _app = context.read<AppState>();
    final device = context.read<AppState>().deviceProfile;
    final profile = device.applyTo(widget.profile).sanitized();
    _profile = profile;
    _deviceActive = device.isComplete;
    _location = device.webLocation ?? widget.location;

    _init(profile);
  }

  /// Riwayat sesi lokal: dicatat tanpa URL / host proxy / kredensial.
  AppState? _app;
  String? _sessionId;

  Future<void> _init(IdentityProfile profile) async {
    _loadNet();
    final state = context.read<AppState>();
    final scenario = state.activeScenario;
    final device = state.deviceProfile;
    // Skenario aktif menang atas Setting profil untuk lokasi, dan kunci IP
    // perangkat tidak dipakai (IP keluar skenario memang IP proxy).
    if (scenario != null) _location = widget.location ?? scenario.location;
    final lockIp = lockIpFor(
      scenarioActive: scenario != null,
      deviceComplete: device.isComplete,
      deviceIp: device.ip,
    );
    _lockIp = lockIp;

    final plan = buildProxyPlan(
      profile: profile,
      entries: state.proxies,
      credentials: await state.proxyCredentialsMap(),
      failover: state.proxyFailover,
      skip: _failedProxyIds,
    );
    if (plan.candidates.isNotEmpty) _proxyActive = true;
    if (mounted) setState(() => _title = 'Memeriksa IP…');

    final sel = await selectProxy(
      plan,
      guard: state.ipGuardEnabled
          ? (cand) async {
              ProxyAuth.use(cand);
              return runIpGuard(proxy: cand?.rule ?? '', expectedIp: lockIp);
            }
          : null,
      onResult: (cand, v) {
        final id = cand.entryId;
        if (id == null) return;
        state.recordProxyHealth(
          id,
          ok: v.allow,
          ip: v.exitIp,
          country: v.exitCountry,
          error: v.allow ? null : v.text,
        );
      },
    );
    if (!mounted) return;
    if (sel.blocked) {
      final text = sel.notes.join('\n');
      WebViewErrorLog.instance.add(
        url: widget.url,
        code: -2,
        description: text,
        type: 'ip_guard',
        mainFrame: true,
      );
      setState(() {
        _loading = false;
        _title = 'Diblokir (gagal tertutup)';
        _blockedReason = '$text\n\n'
            'Halaman tidak dimuat agar IP asli tidak bocor. Perbaiki proxy di '
            'Manajer Proxy, atau matikan Penjaga IP di Pengaturan.';
      });
      return;
    }
    if (sel.notes.isNotEmpty && sel.chosen != null) _snack(sel.notes.last);
    final here = _location;
    final warn = (here == null || sel.verdict == null)
        ? null
        : locationVsExitWarning(here.lat, here.lng, sel.verdict!.exitCountry);
    if (warn != null) _snack(warn);

    final chosen = sel.chosen;
    _activeProxy = chosen;
    ProxyAuth.use(chosen);
    if (chosen != null) {
      final ok = await NativeBridge.setWebProxy(chosen.rule);
      if (!mounted) return;
      if (!ok) {
        WebViewErrorLog.instance.add(
          url: widget.url,
          code: -1,
          description: 'Proxy tidak dapat diterapkan ke WebView',
          type: 'proxy',
          mainFrame: true,
        );
        // Jangan muat halaman tanpa proxy agar IP asli tidak bocor diam-diam.
        ProxyAuth.clear();
        setState(() {
          _loading = false;
          _title = 'Proxy tidak dapat diterapkan';
          _blockedReason =
              'WebView perangkat ini tidak mendukung proxy ${chosen.rule}, atau '
              'pengaturannya gagal (SOCKS5 butuh WebView yang baru). '
              'Halaman tidak dimuat agar IP asli tidak bocor.';
        });
        return;
      }
    }

    if (_sessionId == null) {
      _sessionId = await state.startWebSession(
        exitIp: sel.verdict?.exitIp,
        country: sel.verdict?.exitCountry,
        location: _location,
        proxyRule: chosen?.rule,
      );
      if (!mounted) return;
    }

    // Zona waktu DAN bahasa mengikuti lokasi yang dipakai (bukan nilai tetap
    // profil), supaya jam/locale yang dibaca situs cocok dengan posisinya.
    final loc = _location;
    if (loc != null) {
      final tz = await lookupTimezone(loc.lat, loc.lng, proxy: chosen?.rule ?? '');
      if (!mounted) return;
      if (tz != null) {
        _profile = _profile.copyWith(
          timezone: tz,
          language: localeForTimezone(tz) ?? _profile.language,
        );
      }
    }

    await _prepareEngine();
    if (!mounted) return;
    if (widget.clearCookiesOnStart) {
      try {
        await CookieManager.instance().deleteAllCookies();
      } catch (_) {}
    }
    setState(() => _ready = true);
  }

  /// Menyiapkan UA, dukungan skrip dokumen-awal, dan daftar skrip.
  Future<void> _prepareEngine() async {
    try {
      final info = await NativeBridge.webViewInfo();
      _docStart = info['documentStartSupported'] == true;
    } catch (_) {
      _docStart = false;
    }
    try {
      _defaultUa = await InAppWebViewController.getDefaultUserAgent();
    } catch (_) {}
    _initialUa = _effectiveUa();
    _scripts = _buildScripts();
  }

  String _effectiveUa() {
    if (_desktopMode) return _desktopUa;
    final ua = _profile.effectiveUserAgent;
    return ua.isNotEmpty ? ua : (_defaultUa ?? '');
  }

  /// Skrip yang berjalan SEBELUM skrip halaman, di main frame dan semua
  /// iframe (forMainFrameOnly: false): pemalsuan profil, geolokasi, dan
  /// jembatan pesan perekam.
  List<UserScript> _buildScripts() {
    UserScript at(String src) => UserScript(
          source: src,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        );
    final fp = _desktopMode
        ? FingerprintScript.build(
            _profile,
            uaOverride: _desktopUa,
            platformOverride: 'Win32',
          )
        : FingerprintScript.build(_profile);
    final loc = _location;
    return [
      at(recorderChannelShim),
      at(fp),
      if (loc != null) at(FingerprintScript.buildGeo(loc)),
    ];
  }

  Future<void> _run(String js) async {
    await _controller?.evaluateJavascript(source: js);
  }

  /// Gagal tertutup di tengah sesi: proxy mati -> coba cadangan; tidak ada
  /// yang hidup -> halaman dikosongkan dan diblokir, tidak pernah langsung.
  Future<void> _proxyFailover(String reason) async {
    final cur = _activeProxy;
    if (_failingOver || cur == null) return;
    _failingOver = true;
    try {
      if (cur.entryId != null) _failedProxyIds.add(cur.entryId!);
      WebViewErrorLog.instance.add(
        url: _currentUrl, code: -3,
        description: 'Proxy ${cur.label} gagal: $reason',
        type: 'proxy', mainFrame: true,
      );
      if (mounted) setState(() { _loading = true; _title = 'Mencari proxy cadangan…'; });
      final state = context.read<AppState>();
      final plan = buildProxyPlan(
        profile: _profile,
        entries: state.proxies,
        credentials: await state.proxyCredentialsMap(),
        failover: state.proxyFailover,
        skip: _failedProxyIds,
      );
      // Cadangan harus lolos kunci IP yang sama dengan pemeriksaan awal.
      final sel = await selectProxy(plan, guard: (cand) async {
        ProxyAuth.use(cand);
        return runIpGuard(proxy: cand?.rule ?? '', expectedIp: _lockIp);
      });
      if (!mounted) return;
      final next = sel.chosen;
      if (sel.blocked || next == null || !await NativeBridge.setWebProxy(next.rule)) {
        await _controller?.loadUrl(urlRequest: URLRequest(url: WebUri('about:blank')));
        ProxyAuth.clear();
        setState(() {
          _loading = false;
          _title = 'Diblokir (proxy mati)';
          _blockedReason = 'Proxy ${cur.label} gagal ($reason) dan tidak ada '
              'cadangan yang bekerja. Halaman dihentikan agar IP asli tidak '
              'bocor.';
        });
        return;
      }
      _activeProxy = next;
      ProxyAuth.use(next);
      _snack('Pindah ke proxy cadangan: ${next.label}');
      // IP keluar berubah setelah failover: cek lagi kecocokan dengan lokasi.
      final here = _location;
      final warn = here == null
          ? null
          : locationVsExitWarning(here.lat, here.lng, sel.verdict?.exitCountry);
      if (warn != null) _snack(warn);
      await _controller?.reload();
    } finally {
      _failingOver = false;
    }
  }

  /// Ulangi pemeriksaan setelah diblokir (mis. proxy sudah diperbaiki).
  Future<void> _retryInit() async {
    _failedProxyIds.clear();
    setState(() {
      _blockedReason = null;
      _loading = true;
    });
    await _init(_profile);
  }

  @override
  void dispose() {
    final sid = _sessionId;
    if (sid != null) _app?.endSession(sid);
    if (_proxyActive) NativeBridge.clearWebProxy();
    ProxyAuth.clear();
    _recorder.dispose();
    super.dispose();
  }

  // ---- Rekam halaman -> ZIP (html/css/json) ----

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Saklar utama rekam. Mematikannya saat sedang merekam membuang rekaman.
  Future<void> _setRecordEnabled(bool v) async {
    final state = context.read<AppState>();
    if (!v && _recorder.recording) {
      await _recorder.cancel(_run);
      _snack('Rekam dimatikan. Rekaman yang berjalan dibuang.');
    } else {
      _snack(v ? 'Rekam diaktifkan.' : 'Rekam dimatikan.');
    }
    await state.setRecordEnabled(v);
  }

  Future<void> _toggleRecord() async {
    if (_recBusy) return;
    if (!context.read<AppState>().recordEnabled && !_recorder.recording) return;
    if (!_recorder.recording) {
      if (!_profile.javaScriptEnabled) {
        _snack('Rekam butuh JavaScript. Aktifkan JavaScript di profil.');
        return;
      }
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Mulai merekam?'),
          content: const Text(
            'Selama merekam, permintaan fetch/XHR halaman dicatat (URL tanpa '
            'query, status, dan isi bila JSON). Saat Anda berhenti, HTML dan CSS '
            'halaman disimpan ke ZIP. Cookie, header, dan isian formulir tidak '
            'direkam. Data tetap di perangkat sampai Anda membagikannya.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Mulai'),
            ),
          ],
        ),
      );
      if (go != true || !mounted) return;
      try {
        await _recorder.start(_run);
        _snack('Merekam. Ketuk tombol stop untuk menyimpan.');
      } on RecordingException catch (e) {
        _snack(e.message);
      }
      return;
    }

    var withAssets = true;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Hentikan rekaman'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${_recorder.requestCount} permintaan tercatat. '
                  'Snapshot diambil dari halaman yang sedang terbuka.'),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: withAssets,
                onChanged: (v) => setS(() => withAssets = v ?? true),
                title: const Text('Unduh semua aset (gambar, CSS, font, JS)'),
                subtitle: const Text(
                  'Diunduh dari app lewat proxy profil, tanpa cookie. '
                  'Maks. 300 berkas / 60 MB.',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'discard'),
              child: const Text('Buang'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'continue'),
              child: const Text('Lanjut'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: const Text('Simpan ZIP'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'discard') {
      await _recorder.cancel(_run);
      _snack('Rekaman dibuang.');
      return;
    }
    if (choice != 'save') return;

    setState(() => _recBusy = true);
    try {
      final rec = await _recorder.finish(_run);
      final url = (rec.snapshot['url'] as String?) ?? _currentUrl;
      OfflinePackage? offline;
      if (withAssets) {
        // Proxy yang benar-benar dipakai halaman (bisa dari daftar proxy);
        // yang berlogin tidak bisa dipakai unduhan app, jadi dilewati.
        final ap = _activeProxy;
        final proxy = AssetProxy.fromProfile(ap == null
            ? ''
            : (ap.credentials != null ? 'login@${ap.rule}' : ap.rule));
        if (!proxy.usable) {
          _snack('Unduh aset dilewati: ${proxy.unsupportedReason} tidak bisa '
              'dipakai di luar WebView tanpa membocorkan IP. ZIP tetap dibuat.');
        } else {
          if (mounted) setState(() => _recStatus = 'Mengunduh aset…');
          final results = await downloadAllAssets(
            rec.snapshot,
            fetch: httpAssetFetcher(
              proxy: proxy,
              userAgent: rec.snapshot['ua'] as String?,
              referer: url,
            ),
            onProgress: (d, t) {
              if (mounted) setState(() => _recStatus = 'Mengunduh aset $d/$t…');
            },
          );
          offline = packageAssets(rec.snapshot, results);
        }
      }
      final name = recordingFileName(url, rec.endedAt);
      final path =
          await saveRecordingZip(buildRecordingZip(rec, offline: offline), name);
      _snack(offline == null
          ? 'Disimpan: $name'
          : 'Disimpan: $name (${offline.downloaded} aset, ${offline.failed} gagal)');
      await shareRecordingZip(path);
    } on RecordingException catch (e) {
      _snack('${e.message} Rekaman masih berjalan, coba lagi.');
    } catch (e) {
      _snack('Gagal menyimpan rekaman: $e');
    } finally {
      if (mounted) {
        setState(() {
          _recBusy = false;
          _recStatus = null;
        });
      }
    }
  }

  /// Menyuntik profil (UA, perangkat, bahasa, zona waktu, layar, WebRTC, ...)
  /// ke halaman. Aman dipanggil berulang. Di mode desktop, JavaScript harus
  /// melaporkan UA desktop yang sama dengan header HTTP.
  Future<void> _injectFingerprint() async {
    if (_docStart) return; // sudah disuntik sebelum dokumen oleh WebView
    try {
      await _run(_desktopMode
          ? FingerprintScript.build(
              _profile,
              uaOverride: _desktopUa,
              platformOverride: 'Win32',
            )
          : FingerprintScript.build(_profile));
    } catch (_) {}
  }

  Future<void> _injectGeo() async {
    if (_docStart) return;
    final loc = _location;
    if (loc == null) return;
    try {
      await _run(FingerprintScript.buildGeo(loc));
    } catch (_) {}
  }

  Future<void> _applyUserAgent(IdentityProfile profile) async {
    await _controller?.setSettings(
      settings: InAppWebViewSettings(userAgent: _effectiveUa()),
    );
  }

  Future<void> _loadNet() async {
    try {
      final n = await NativeBridge.networkStatus();
      if (mounted) {
        setState(() {
          final label = n['label']?.toString() ?? '—';
          final online = n['online'] == true;
          _netLabel = online ? 'Jaringan: $label' : 'Offline / lemah: $label';
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleDesktop() async {
    setState(() => _desktopMode = !_desktopMode);
    await _applyUserAgent(_profile);
    // Skrip dokumen-awal berisi UA/platform: ganti dengan versi mode baru.
    await _controller?.removeAllUserScripts();
    _scripts = _buildScripts();
    await _controller?.addUserScripts(userScripts: _scripts);
    await _controller?.reload();
  }

  Future<void> _copyUrl() async {
    await Clipboard.setData(ClipboardData(text: _currentUrl));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Alamat halaman disalin')),
      );
    }
  }

  Future<void> _openExternal() async {
    final uri = Uri.tryParse(_currentUrl);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  /// Dipakai dari menu: menghapus data itu berisiko membuat pengguna keluar
  /// dari akun, jadi minta konfirmasi dalam bahasa biasa.
  Future<void> _confirmClearAndReload() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus data situs?'),
        content: const Text(
          'Cookie, cache, dan data penyimpanan di jendela WRT akan dihapus. '
          'Anda mungkin keluar (logout) dari akun di situs yang sedang dibuka. '
          'Halaman akan dimuat ulang.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus dan muat ulang'),
          ),
        ],
      ),
    );
    if (ok == true) await _clearAndReload();
  }

  Future<void> _clearAndReload() async {
    try {
      await CookieManager.instance().deleteAllCookies();
      await InAppWebViewController.clearAllCache();
      await _controller?.webStorage.localStorage.clear();
    } catch (_) {}
    await _controller?.reload();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cookie dan cache sudah dihapus')),
      );
    }
  }

  /// Info sesi: urai parameter identitas di URL halaman saat ini, baca
  /// identitas browser/perangkat dari halaman, lalu tampilkan panelnya.
  /// Hanya dibaca; tidak ada yang diubah atau disimpan (URL beserta token
  /// tetap di memori).
  Future<void> _showSessionInfo() async {
    final profile = _profile;
    String url = _currentUrl;
    try {
      url = (await _controller?.getUrl())?.toString() ?? _currentUrl;
    } catch (_) {}

    Map<String, dynamic>? live;
    String? note;
    if (_blockedReason != null) {
      note = 'Halaman belum dimuat, jadi nilai dari halaman belum bisa dibaca.';
    } else if (!profile.javaScriptEnabled) {
      note = 'JavaScript dimatikan di profil: nilai dari halaman tidak dibaca '
          '(situs juga tidak bisa membacanya lewat JavaScript).';
    } else {
      try {
        final raw = await _controller
            ?.evaluateJavascript(source: SessionInfo.probeScript);
        live = SessionInfo.parseProbe(decodeJsResult(raw ?? ''));
        if (live == null) note = 'Gagal mengurai hasil pembacaan halaman.';
      } catch (e) {
        note = 'Gagal membaca dari halaman: $e';
      }
    }
    if (!mounted) return;

    final urlIds = SessionInfo.parseUrl(url);
    final rows = SessionInfo.buildRows(
      profile: profile,
      live: live,
      urlIds: urlIds,
      desktopMode: _desktopMode,
      proxyActive: _proxyActive,
    );
    await SessionInfoSheet.show(
      context,
      url: url,
      profileName: profile.name,
      urlIds: urlIds,
      rows: rows,
      note: note,
      onClear: _clearAndReload,
    );
  }

  Widget _buildWebView() {
    final geoSpoofed = _location != null;
    return InAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(widget.url)),
      initialUserScripts: UnmodifiableListView(_scripts),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: _profile.javaScriptEnabled,
        userAgent: _initialUa,
        useShouldOverrideUrlLoading: true,
        supportMultipleWindows: false,
        allowFileAccess: false,
        allowContentAccess: false,
        // Gagal tertutup untuk lokasi: skrip menggantikan navigator.geolocation
        // di semua frame; izin lokasi native juga ditutup supaya posisi asli
        // tak pernah sampai ke halaman.
        geolocationEnabled: !geoSpoofed,
      ),
      onWebViewCreated: (c) {
        _controller = c;
        c.addJavaScriptHandler(
          handlerName: 'WrtRec',
          callback: (args) {
            if (args.isNotEmpty) _recorder.onMessage(args.first.toString());
            return null;
          },
        );
      },
      onReceivedHttpAuthRequest: proxyAuthHandler,
      onGeolocationPermissionsShowPrompt: geoSpoofed
          ? (c, origin) async => GeolocationPermissionShowPromptResponse(
                origin: origin,
                allow: false,
                retain: false,
              )
          : null,
      shouldOverrideUrlLoading: (c, action) async {
        if (!action.isForMainFrame) return NavigationActionPolicy.ALLOW;
        final scheme = action.request.url?.scheme.toLowerCase();
        if (scheme == 'http' || scheme == 'https' || scheme == 'about') {
          return NavigationActionPolicy.ALLOW;
        }
        // javascript:, intent:, file:, dll. tidak boleh membuka halaman utama.
        return NavigationActionPolicy.CANCEL;
      },
      onProgressChanged: (c, p) {
        if (!_docStart && _fpEarlyTries < 4) {
          _fpEarlyTries++;
          _injectFingerprint();
        }
        if (mounted) setState(() => _progress = p / 100);
      },
      onLoadStart: (c, url) {
        _fpEarlyTries = 0;
        _injectFingerprint();
        _injectGeo();
        _recorder.reinstall(_run);
        if (!mounted) return;
        setState(() {
          _loading = true;
          _currentUrl = url?.toString() ?? _currentUrl;
        });
      },
      onLoadStop: (c, uri) async {
        final url = uri?.toString() ?? _currentUrl;
        await _injectFingerprint();
        await _injectGeo();
        await _recorder.reinstall(_run);
        final t = await c.getTitle();
        final back = await c.canGoBack();
        final fwd = await c.canGoForward();
        if (!mounted) return;
        setState(() {
          _loading = false;
          _title = (t != null && t.isNotEmpty) ? t : url;
          _currentUrl = url;
          _canGoBack = back;
          _canGoForward = fwd;
        });
        widget.onVisited?.call(url, t);
      },
      onReceivedError: (c, request, err) {
        final main = request.isForMainFrame != false;
        // Semua galat dicatat untuk Diagnosa jaringan (panel Kopilot).
        WebViewErrorLog.instance.add(
          url: _currentUrl.isNotEmpty ? _currentUrl : widget.url,
          code: err.type.toNativeValue() ?? 0,
          description: err.description,
          type: err.type.toString(),
          mainFrame: main,
        );
        if (!main || !mounted) return;
        final d = err.description.toUpperCase();
        if (_activeProxy != null &&
            (d.contains('PROXY') || d.contains('TUNNEL'))) {
          _proxyFailover(err.description);
          return;
        }
        setState(() {
          _loading = false;
          _title = 'Error memuat halaman';
        });
      },
    );
  }

  void _showMenu() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.refresh),
                title: const Text('Muat ulang halaman'),
                onTap: () {
                  Navigator.pop(ctx);
                  _controller?.reload();
                },
              ),
              if (_canGoForward)
                ListTile(
                  leading: const Icon(Icons.arrow_forward),
                  title: const Text('Maju ke halaman berikutnya'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _controller?.goForward();
                  },
                ),
              ListTile(
                leading: const Icon(Icons.copy),
                title: const Text('Salin alamat halaman'),
                onTap: () {
                  Navigator.pop(ctx);
                  _copyUrl();
                },
              ),
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: const Text('Buka di Chrome / browser biasa'),
                subtitle: const Text('Perlindungan profil WRT tidak berlaku di sana'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openExternal();
                },
              ),
              ListTile(
                leading: Icon(_desktopMode ? Icons.smartphone : Icons.desktop_windows),
                title: Text(_desktopMode ? 'Pakai tampilan ponsel' : 'Pakai tampilan desktop'),
                subtitle: const Text('Berguna bila situs terlihat berantakan'),
                onTap: () {
                  Navigator.pop(ctx);
                  _toggleDesktop();
                },
              ),
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: const Text('Hapus cookie dan cache'),
                subtitle: const Text('Bisa membuat Anda keluar dari akun'),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmClearAndReload();
                },
              ),
              ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: const Text('Lihat data yang terbaca situs'),
                subtitle: const Text('ID di alamat halaman dan identitas perangkat'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showSessionInfo();
                },
              ),
              SwitchListTile(
                secondary: Icon(
                  Icons.fiber_manual_record,
                  color: context.read<AppState>().recordEnabled
                      ? Colors.red
                      : null,
                ),
                title: const Text('Tombol rekam halaman'),
                subtitle: Text(context.read<AppState>().recordEnabled
                    ? 'Menyala: tombol rekam muncul di bagian atas'
                    : 'Mati: tombol rekam disembunyikan'),
                value: context.read<AppState>().recordEnabled,
                onChanged: _recBusy
                    ? null
                    : (v) {
                        Navigator.pop(ctx);
                        _setRecordEnabled(v);
                      },
              ),
            ],
          ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recordEnabled = context.watch<AppState>().recordEnabled;
    return PopScope(
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _canGoBack) _controller?.goBack();
      },
      child: Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16),
            ),
            Text(
              '${_profile.name}'
              '${_deviceActive ? ' · ${_profile.deviceModel}' : ''}'
              '${_desktopMode ? ' · Desktop' : ''}'
              '${_profile.blockWebRtc ? ' · WebRTC off' : ''}'
              '${_location != null ? ' · Lokasi: ${_location!.name}' : ''}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          if (recordEnabled || _recorder.recording)
            ListenableBuilder(
            listenable: _recorder,
            builder: (context, _) => IconButton(
              tooltip: _recorder.recording
                  ? 'Hentikan rekaman (${_recorder.requestCount})'
                  : 'Rekam halaman (simpan ke berkas ZIP)',
              icon: Icon(
                _recorder.recording
                    ? Icons.stop_circle
                    : Icons.fiber_manual_record_outlined,
                color: _recorder.recording ? Colors.red : null,
              ),
              onPressed: _recBusy ? null : _toggleRecord,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.more_vert),
            tooltip: 'Menu lainnya',
            onPressed: _showMenu,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_loading)
            LinearProgressIndicator(value: _progress > 0 ? _progress : null),
          ListenableBuilder(
            listenable: _recorder,
            builder: (context, _) => _recorder.recording
                ? Container(
                    width: double.infinity,
                    color: Colors.red.withValues(alpha: 0.15),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Text(
                      'Merekam · ${_recorder.requestCount} permintaan',
                      style: theme.textTheme.labelSmall,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          if (_recStatus != null)
            Container(
              width: double.infinity,
              color: theme.colorScheme.secondaryContainer,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text(_recStatus!, style: theme.textTheme.labelSmall),
            ),
          if (_netLabel.isNotEmpty)
            Container(
              width: double.infinity,
              color: _netLabel.startsWith('Offline')
                  ? Colors.orange.withValues(alpha: 0.2)
                  : null,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text(_netLabel, style: theme.textTheme.labelSmall),
            ),
          Expanded(
            child: _blockedReason != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_blockedReason!, textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _retryInit,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Coba lagi'),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: const Icon(Icons.arrow_back),
                            label: const Text('Kembali ke WRT'),
                          ),
                        ],
                      ),
                    ),
                  )
                : (_ready ? _buildWebView() : const SizedBox.expand()),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: theme.colorScheme.surfaceContainerHighest,
            child: Text(
              _currentUrl,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall,
            ),
          ),
          // Tombol navigasi yang selalu terlihat (tanpa harus membuka menu)
          Material(
            color: theme.colorScheme.surfaceContainer,
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  _ToolButton(
                    icon: Icons.arrow_back,
                    label: 'Kembali',
                    onTap: () {
                      if (_canGoBack) {
                        _controller?.goBack();
                      } else {
                        Navigator.of(context).maybePop();
                      }
                    },
                  ),
                  _ToolButton(
                    icon: Icons.arrow_forward,
                    label: 'Maju',
                    onTap: _canGoForward ? () => _controller?.goForward() : null,
                  ),
                  _ToolButton(
                    icon: Icons.refresh,
                    label: 'Muat ulang',
                    onTap: () => _controller?.reload(),
                  ),
                  _ToolButton(
                    icon: Icons.copy,
                    label: 'Salin alamat',
                    onTap: _copyUrl,
                  ),
                  _ToolButton(
                    icon: Icons.more_horiz,
                    label: 'Lainnya',
                    onTap: _showMenu,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }
}

/// Tombol bilah bawah WebView: ikon + tulisan, tinggi 56, mati bila [onTap] null.
class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = onTap == null
        ? theme.disabledColor
        : theme.colorScheme.onSurface;
    return Expanded(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 56,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 24, color: color),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
