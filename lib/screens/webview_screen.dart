import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../models/identity_profile.dart';
import '../models/saved_location.dart';
import '../providers/app_state.dart';
import '../services/fingerprint_script.dart';
import '../services/native_bridge.dart';
import '../services/network_diagnostics.dart';
import '../services/asset_downloader.dart';
import '../services/offline_package.dart';
import '../services/page_recorder.dart';
import '../services/recording_export.dart';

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
  late final WebViewController _controller;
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
    final profile = widget.profile.sanitized();

    _controller = WebViewController()
      ..setJavaScriptMode(
        profile.javaScriptEnabled
            ? JavaScriptMode.unrestricted
            : JavaScriptMode.disabled,
      )
      ..addJavaScriptChannel(
        'WrtRec',
        onMessageReceived: (m) => _recorder.onMessage(m.message),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (req) {
            if (!req.isMainFrame) return NavigationDecision.navigate;
            final scheme = Uri.tryParse(req.url)?.scheme.toLowerCase();
            if (scheme == 'http' || scheme == 'https' || scheme == 'about') {
              return NavigationDecision.navigate;
            }
            // javascript:, intent:, file:, dll. tidak boleh membuka halaman utama.
            return NavigationDecision.prevent;
          },
          onProgress: (p) {
            if (mounted) setState(() => _progress = p / 100);
          },
          onPageStarted: (url) {
            _injectGeo();
            // Pasang kait rekam sedini mungkin; onPageFinished memasang lagi
            // (aman: kait selalu dibungkus dari fetch/XHR asli).
            _recorder.reinstall(_controller);
            if (!mounted) return;
            setState(() {
              _loading = true;
              _currentUrl = url;
            });
          },
          onPageFinished: (url) async {
            try {
              final js = FingerprintScript.build(profile);
              await _controller.runJavaScript(js);
            } catch (_) {}
            await _injectGeo();
            await _recorder.reinstall(_controller);

            final t = await _controller.getTitle();
            final back = await _controller.canGoBack();
            final fwd = await _controller.canGoForward();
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
          onWebResourceError: (err) {
            // Semua galat dicatat untuk Diagnosa jaringan (panel Kopilot).
            WebViewErrorLog.instance.add(
              url: _currentUrl.isNotEmpty ? _currentUrl : widget.url,
              code: err.errorCode,
              description: err.description,
              type: err.errorType?.name,
              mainFrame: err.isForMainFrame != false,
            );
            // Galat sub-resource (iklan/gambar terblokir, dll) tidak mengubah UI.
            if (err.isForMainFrame == false || !mounted) return;
            setState(() {
              _loading = false;
              _title = 'Error memuat halaman';
            });
          },
        ),
      );

    _init(profile);
  }

  Future<void> _init(IdentityProfile profile) async {
    _loadNet();
    final proxy = profile.proxy.trim();
    if (proxy.isNotEmpty) {
      final ok = await NativeBridge.setWebProxy(proxy);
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
        setState(() {
          _loading = false;
          _title = 'Proxy tidak dapat diterapkan';
          _blockedReason =
              'WebView perangkat ini tidak mendukung proxy, atau pengaturannya gagal. '
              'Halaman tidak dimuat agar IP asli tidak bocor. '
              'Kosongkan proxy di profil untuk memuat tanpa proxy.';
        });
        return;
      }
      _proxyActive = true;
    }
    await _applyUserAgent(profile);
    if (!mounted) return;
    await _bootstrap();
  }

  @override
  void dispose() {
    if (_proxyActive) NativeBridge.clearWebProxy();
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
      await _recorder.cancel(_controller);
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
      if (!widget.profile.sanitized().javaScriptEnabled) {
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
        await _recorder.start(_controller);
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
      await _recorder.cancel(_controller);
      _snack('Rekaman dibuang.');
      return;
    }
    if (choice != 'save') return;

    setState(() => _recBusy = true);
    try {
      final rec = await _recorder.finish(_controller);
      final url = (rec.snapshot['url'] as String?) ?? _currentUrl;
      OfflinePackage? offline;
      if (withAssets) {
        final proxy = AssetProxy.fromProfile(widget.profile.proxy);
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

  Future<void> _injectGeo() async {
    final loc = widget.location;
    if (loc == null) return;
    try {
      await _controller.runJavaScript(FingerprintScript.buildGeo(loc));
    } catch (_) {}
  }

  Future<void> _bootstrap() async {
    if (widget.clearCookiesOnStart) {
      try {
        await WebViewCookieManager().clearCookies();
      } catch (_) {}
    }
    await _controller.loadRequest(Uri.parse(widget.url));
  }

  Future<void> _applyUserAgent(IdentityProfile profile) async {
    if (_desktopMode) {
      await _controller.setUserAgent(_desktopUa);
    } else if (profile.userAgent.isNotEmpty) {
      await _controller.setUserAgent(profile.userAgent);
    } else {
      await _controller.setUserAgent(null);
    }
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
    await _applyUserAgent(widget.profile.sanitized());
    await _controller.reload();
  }

  Future<void> _copyUrl() async {
    await Clipboard.setData(ClipboardData(text: _currentUrl));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('URL disalin')),
      );
    }
  }

  Future<void> _openExternal() async {
    final uri = Uri.tryParse(_currentUrl);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _clearAndReload() async {
    try {
      await WebViewCookieManager().clearCookies();
      await _controller.clearCache();
      await _controller.clearLocalStorage();
    } catch (_) {}
    await _controller.reload();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cookie & cache dibersihkan')),
      );
    }
  }

  void _showMenu() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                secondary: Icon(
                  Icons.fiber_manual_record,
                  color: context.read<AppState>().recordEnabled
                      ? Colors.red
                      : null,
                ),
                title: const Text('Fitur rekam'),
                subtitle: Text(context.read<AppState>().recordEnabled
                    ? 'Aktif'
                    : 'Nonaktif'),
                value: context.read<AppState>().recordEnabled,
                onChanged: _recBusy
                    ? null
                    : (v) {
                        Navigator.pop(ctx);
                        _setRecordEnabled(v);
                      },
              ),
              ListTile(
                leading: Icon(_desktopMode ? Icons.smartphone : Icons.desktop_windows),
                title: Text(_desktopMode ? 'Mode ponsel' : 'Mode desktop'),
                onTap: () {
                  Navigator.pop(ctx);
                  _toggleDesktop();
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy),
                title: const Text('Salin URL'),
                onTap: () {
                  Navigator.pop(ctx);
                  _copyUrl();
                },
              ),
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: const Text('Buka di browser sistem'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openExternal();
                },
              ),
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: const Text('Hapus cookie & cache, muat ulang'),
                onTap: () {
                  Navigator.pop(ctx);
                  _clearAndReload();
                },
              ),
              ListTile(
                leading: const Icon(Icons.refresh),
                title: const Text('Muat ulang'),
                onTap: () {
                  Navigator.pop(ctx);
                  _controller.reload();
                },
              ),
            ],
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
        if (!didPop && _canGoBack) _controller.goBack();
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
              '${widget.profile.name}${_desktopMode ? ' · Desktop' : ''}'
              '${widget.profile.blockWebRtc ? ' · WebRTC off' : ''}'
              '${widget.location != null ? ' · Lokasi: ${widget.location!.name}' : ''}',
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
                  : 'Rekam halaman ke ZIP',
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
            icon: const Icon(Icons.arrow_back_ios_new, size: 18),
            onPressed: _canGoBack ? () => _controller.goBack() : null,
          ),
          IconButton(
            icon: const Icon(Icons.arrow_forward_ios, size: 18),
            onPressed: _canGoForward ? () => _controller.goForward() : null,
          ),
          IconButton(
            icon: const Icon(Icons.more_vert),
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
                      child: Text(_blockedReason!, textAlign: TextAlign.center),
                    ),
                  )
                : WebViewWidget(controller: _controller),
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
        ],
      ),
    ),
    );
  }
}
