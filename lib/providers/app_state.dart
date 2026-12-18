import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_info.dart';
import '../models/device_profile.dart';
import '../services/app_log.dart';
import '../services/backup_format.dart';
import '../models/identity_profile.dart';
import '../models/network_setup.dart';
import '../models/proxy_entry.dart';
import '../models/scenario_preset.dart';
import '../models/saved_location.dart';
import '../models/url_history.dart';
import '../services/app_service.dart';
import '../services/apply_profile.dart';
import '../services/copilot_service.dart';
import '../services/device_profile_service.dart';
import '../services/history_service.dart';
import '../services/ip_options.dart' show decodeIpHistory, pushIpHistory;
import '../services/ip_guard.dart'
    show GuardLevel, isPublicIp, measureDeviceExitIp, measureDeviceExitIpViaProxy;
import '../services/location_service.dart';
import '../services/network_diagnostics.dart';
import '../services/prefs_keys.dart';
import '../services/native_bridge.dart';
import '../services/net_route.dart';
import '../services/proxy_auth.dart';
import '../services/proxy_resolver.dart';
import '../services/session_history.dart';
import '../services/profile_service.dart';
import '../services/proxy_store.dart';
import '../services/ai_provider.dart';
import '../utils/omnibox.dart';
import 'package:uuid/uuid.dart';

class AppState extends ChangeNotifier {
  static const _aiKeySecureStorageKey = 'wrt_ai_key_v2';
  static const _aiKeySecureStoragePrefix = 'wrt_ai_key_v2_';
  static const _legacyAiKeySecureStorageKey = 'wrt_openrouter_key_v1';
  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  final ProfileService _profileService = ProfileService();
  final HistoryService _historyService = HistoryService();
  final LocationService _locationService = LocationService();
  final DeviceProfileService _deviceProfileService = DeviceProfileService();

  final ProxyStore proxyStore = ProxyStore();

  /// Daftar proxy (urutan = prioritas cadangan) dan saklar failover.
  List<ProxyEntry> proxies = [];
  bool proxyFailover = true;

  /// Preset skenario satu ketukan dan yang sedang berlaku.
  List<ScenarioPreset> scenarios = [];
  String? activeScenarioId;

  ScenarioPreset? get activeScenario {
    final id = activeScenarioId;
    if (id == null) return null;
    for (final s in scenarios) {
      if (s.id == id) return s;
    }
    return null;
  }

  List<IdentityProfile> profiles = [];
  IdentityProfile? activeProfile;
  List<UrlHistoryEntry> history = [];
  List<AppInfoModel> installedApps = [];
  List<AppInfoModel> filteredApps = [];
  AppSortMode appSort = AppSortMode.nama;
  Set<String> favoritePackages = {};

  /// Lokasi custom tersimpan + lokasi yang sedang dipakai sebagai "lokasi berada".
  List<SavedLocation> savedLocations = [];
  ActiveLocation? activeLocation;

  /// Setting profil (nama/IP/lokasi/email perangkat). Bila lengkap, dipakai
  /// otomatis oleh WRT Web di setiap situs.
  DeviceProfile deviceProfile = DeviceProfile.empty;

  /// IP perangkat yang pernah disimpan (terbaru di depan, maks. 6).
  List<String> ipHistory = const [];

  /// Setting jaringan: mode (tanpa VPN / VPN lokal), proxy pilihan, DNS publik.
  NetworkSetup networkSetup = NetworkSetup.defaults;

  bool loadingApps = false;
  bool loadingProfiles = false;
  String? statusMessage;
  String? _errorMessage;
  String? get errorMessage => _errorMessage;
  /// Setiap galat baru dicatat ke Log aktivitas (dengan cara memperbaikinya).
  set errorMessage(String? v) {
    if (v != null && v != _errorMessage) AppLog.add(AppLogLevel.error, 'aplikasi', v);
    _errorMessage = v;
  }
  bool includeSystemApps = false;
  bool clearCookiesEachSession = false;
  bool desktopModeDefault = false;

  /// Mesin pencari kolom WRT Web (duckduckgo | google | bing | brave). Dibuka di WebView WRT.
  String searchEngine = 'duckduckgo';
  bool autoStatusOverlay = true;

  /// system | light | dark
  String themeMode = 'system';

  /// orange | aqua | violet | forest | rose | ocean | amber
  String themePalette = 'orange';

  /// auto (penuh sekali, lalu singkat) | full | short | off
  String splashMode = 'auto';

  /// Kopilot AI (provider dipilih pengguna). Riwayat obrolan hanya di memori.
  late final CopilotChat copilot = CopilotChat()..route = resolveAiRoute;

  /// Diagnosa jaringan (tab di panel Kopilot). Hasil hanya di memori.
  final NetworkDiagnostics diagnostics = NetworkDiagnostics();
  bool copilotEnabled = true;

  /// AI boleh membaca halaman web / layar aplikasi yang terbuka (hanya saat
  /// pengguna bertanya). Di luar WRT, butuh izin Aksesibilitas dari pengguna.
  bool aiReadScreen = true;

  /// Domain milik pengguna sendiri. Hanya halaman di domain ini yang boleh diedit AI.
  List<String> ownedSites = [];

  /// Mode Agen: AI boleh mengoperasikan layar (ketuk/ketik/gulir) setelah
  /// pengguna menyetujui tiap langkah. Mati secara bawaan.
  bool aiAgent = false;

  /// Langkah aman dijalankan tanpa tanya. Langkah sensitif tetap selalu ditanya.
  bool aiAgentAuto = false;

  /// Mode Pengaturan: AI boleh mengoperasikan pengaturan/izin/pemasang, dengan
  /// persetujuan di SETIAP langkah (saling lepas dengan [aiAgentAuto]).
  bool aiAgentSettings = false;

  /// AiCC Pro (dikelola native, hanya dibaca di sini): menentukan batas langkah agen. Lihat [agentMaxStepsFor].
  bool aiPro = false;

  /// Saklar utama fitur rekam halaman (tombol rekam di WRT Web).
  bool recordEnabled = true;

  /// Saklar fitur HAR (rekam jaringan). Mati = tombol HAR disembunyikan dan
  /// rekaman baru tidak bisa dimulai. Berkas HAR yang sudah ada tetap bisa dibuka.
  bool harEnabled = true;

  /// Penjaga IP: ukur IP keluar sebelum halaman dimuat; blokir bila proxy tidak
  /// bekerja atau IP tidak sama dengan IP kunci (Setting profil).
  bool ipGuardEnabled = true;

  /// Hasil Penjaga IP terakhir dari sesi WRT Web (null = belum pernah).
  /// Dipakai banner WRT Web untuk mewarnai animasinya.
  GuardLevel? lastGuardLevel;

  /// Catat hasil Penjaga IP. Memberi tahu pendengar hanya bila berubah.
  void reportGuardLevel(GuardLevel? level) {
    if (level == lastGuardLevel) return;
    lastGuardLevel = level;
    notifyListeners();
  }

  /// WRT Droid: terapkan Setting profil (lokasi tiruan) sebelum membuka aplikasi.
  bool autoApplyProfile = false;
  String aiProviderId = AiProvider.openAi.id;
  AiProvider get aiProvider => AiProviderDetails.fromId(aiProviderId);
  final Map<String, String> _aiKeys = {};
  String get aiKey => aiKeyFor(aiProvider);
  String aiKeyFor(AiProvider provider) => _aiKeys[provider.id] ?? '';
  String aiModel = CopilotChat.defaultModel;
  String aiWorkerEndpoint = '';
  String get aiEndpointHost {
    if (aiProvider == AiProvider.cloudflareWorker) {
      final host = Uri.tryParse(aiWorkerEndpoint)?.host;
      return host != null && host.isNotEmpty ? host : 'api.cloudflare.com';
    }
    return Uri.parse(aiProvider.defaultBaseUrl).host;
  }
  String appSearchQuery = '';

  /// URL yang masuk lewat share / deep link.
  String? pendingSharedUrl;

  /// True setelah [init] selesai memuat pengaturan (dipakai gerbang kunci).
  bool ready = false;

  /// Kunci aplikasi (biometrik / PIN perangkat) dan jeda sebelum minta lagi.
  bool appLockEnabled = false;
  int lockGraceSec = 60;

  /// Rute koneksi kecil (pencarian tempat, tile peta) + cache tile offline.
  RouteMode smallRoute = RouteMode.proxy;
  bool tileCacheEnabled = true;

  /// Riwayat sesi lokal (tanpa data sensitif).
  final SessionHistoryService _sessionService = SessionHistoryService();
  List<SessionRecord> sessions = [];
  bool sessionLogEnabled = true;
  String? _mockSessionId;

  Future<void> init() async {
    loadingProfiles = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      profiles = await _profileService.loadAll();
      activeProfile = await _profileService.getActive();
      history = await _historyService.load();
      savedLocations = await _locationService.loadSaved();
      activeLocation = await _locationService.loadActive();
      deviceProfile = await _deviceProfileService.load();
      ipHistory = decodeIpHistory(prefs.getString(PrefsKeys.ipHistory));
      networkSetup =
          NetworkSetup.fromJsonString(prefs.getString(PrefsKeys.networkSetup));
      proxies = await proxyStore.load();
      proxyFailover = await proxyStore.loadFailover();
      scenarios =
          ScenarioPreset.decodeList(prefs.getString(PrefsKeys.scenarios));
      if (!prefs.containsKey(PrefsKeys.scenarios)) {
        scenarios = ScenarioPreset.defaults();
        await prefs.setString(
            PrefsKeys.scenarios, ScenarioPreset.encodeList(scenarios));
      }
      activeScenarioId = prefs.getString(PrefsKeys.activeScenario);
      favoritePackages =
          (prefs.getStringList(PrefsKeys.favoritePackages) ?? []).toSet();
      appSort = AppSortMode.values.asNameMap()[prefs.getString(PrefsKeys.appSort)] ??
          AppSortMode.nama;
      proxyAutoTestMinutes = prefs.getInt(PrefsKeys.proxyAutoTest) ?? 0;
      clearCookiesEachSession =
          prefs.getBool(PrefsKeys.clearCookiesEachSession) ?? false;
      desktopModeDefault = prefs.getBool(PrefsKeys.desktopModeDefault) ?? false;
      searchEngine = SearchEngine.fromKey(prefs.getString(PrefsKeys.searchEngine)).name;
      autoStatusOverlay = prefs.getBool(PrefsKeys.autoStatusOverlay) ?? true;
      themeMode = prefs.getString(PrefsKeys.themeMode) ?? 'system';
      final savedPalette = prefs.getString(PrefsKeys.themePalette);
      themePalette = const {
        'orange',
        'aqua',
        'violet',
        'forest',
        'rose',
        'ocean',
        'amber',
      }.contains(savedPalette)
          ? savedPalette!
          : 'orange';
      splashMode = prefs.getString(PrefsKeys.splashMode) ?? 'auto';
      copilotEnabled = prefs.getBool(PrefsKeys.copilotEnabled) ?? true;
      aiReadScreen = prefs.getBool(PrefsKeys.aiReadScreen) ?? true;
      ownedSites = prefs.getStringList(PrefsKeys.ownedSites) ?? [];
      aiAgent = prefs.getBool(PrefsKeys.aiAgent) ?? false;
      aiAgentAuto = prefs.getBool(PrefsKeys.aiAgentAuto) ?? false;
      aiAgentSettings = (prefs.getBool(PrefsKeys.aiAgentSettings) ?? false) && aiAgent;
      if (aiAgentSettings) aiAgentAuto = false;
      recordEnabled = prefs.getBool(PrefsKeys.recordEnabled) ?? true;
      harEnabled = prefs.getBool(PrefsKeys.harEnabled) ?? true;
      ipGuardEnabled = prefs.getBool(PrefsKeys.ipGuard) ?? true;
      autoApplyProfile = prefs.getBool(PrefsKeys.autoApplyProfile) ?? false;
      aiProviderId = prefs.getString(PrefsKeys.aiProvider) ?? AiProvider.openAi.id;
      final provider = AiProviderDetails.fromId(aiProviderId);
      aiProviderId = provider.id;
      aiModel = currentModel(provider, prefs.getString(PrefsKeys.aiModel) ?? '');
      aiWorkerEndpoint = prefs.getString(PrefsKeys.aiWorkerEndpoint) ?? '';
      // Kunci AI disimpan terenkripsi. OpenRouter lama tidak bisa dipakai ke
      // provider baru; hapus dari perangkat agar tidak terkirim ke provider salah.
      try {
        for (final supported in AiProvider.values) {
          _aiKeys[supported.id] = await _secureStorage.read(
                key: '$_aiKeySecureStoragePrefix${supported.id}',
              ) ??
              '';
        }
        final priorGenericKey = await _secureStorage.read(key: _aiKeySecureStorageKey);
        if (priorGenericKey != null && priorGenericKey.isNotEmpty) {
          _aiKeys[aiProviderId] = priorGenericKey;
          await _secureStorage.write(
            key: '$_aiKeySecureStoragePrefix$aiProviderId',
            value: priorGenericKey,
          );
          await _secureStorage.delete(key: _aiKeySecureStorageKey);
        }
        await _secureStorage.delete(key: _legacyAiKeySecureStorageKey);
        await prefs.remove(PrefsKeys.openRouterKey);
      } catch (_) {
        _aiKeys.clear();
      }
      await prefs.remove(PrefsKeys.openRouterModel);
      appLockEnabled = prefs.getBool(PrefsKeys.appLock) ?? false;
      lockGraceSec = prefs.getInt(PrefsKeys.lockGraceSec) ?? 60;
      smallRoute = routeModeFrom(prefs.getString(PrefsKeys.smallRoute));
      tileCacheEnabled = prefs.getBool(PrefsKeys.tileCache) ?? true;
      sessionLogEnabled = prefs.getBool(PrefsKeys.sessionLog) ?? true;
      sessions = await _sessionService.load();
      if (appLockEnabled) await NativeBridge.setSecureScreen(true);
      NativeBridge.listen();
      NativeBridge.onAiToggled = _onNativeAiToggled;
      // Saklar AI bisa diubah lewat tombol melayang saat app mati: native yang terbaru.
      final aiSt = await NativeBridge.aiState();
      if (aiSt['enabled'] is bool && aiSt['enabled'] != copilotEnabled) {
        copilotEnabled = aiSt['enabled'] as bool;
        await prefs.setBool(PrefsKeys.copilotEnabled, copilotEnabled);
      }
      // Izin agen juga bisa diubah dari menu native saat app mati. Ikuti native SEBELUM mendorong
      // konfigurasi, kalau tidak salinan lama di sini menimpa keputusan terbaru pengguna.
      await _adoptNativeAgentState(aiSt);
      await pushAiConfig();
      await _pushOverlayDevice();
    } catch (e) {
      errorMessage = 'Gagal memuat data: $e';
    } finally {
      loadingProfiles = false;
      ready = true;
      notifyListeners();
    }
    unawaited(closeStaleMockSessions());
    await refreshApps();
  }

  Future<void> refreshApps() async {
    loadingApps = true;
    errorMessage = null;
    notifyListeners();
    try {
      installedApps = await AppService.getInstalledApps(
        includeSystem: includeSystemApps,
      );
      _applyAppFilter();
      statusMessage = '${installedApps.length} aplikasi dimuat';
    } catch (e) {
      errorMessage = 'Gagal memuat daftar aplikasi: $e';
      installedApps = [];
      filteredApps = [];
    } finally {
      loadingApps = false;
      notifyListeners();
    }
  }

  void setAppSearch(String q) {
    appSearchQuery = q;
    _applyAppFilter();
    notifyListeners();
  }

  void _applyAppFilter() {
    filteredApps = filterAndSortApps(
      installedApps,
      query: appSearchQuery,
      sort: appSort,
      favorites: favoritePackages,
    );
  }

  /// Ubah urutan daftar aplikasi dan simpan pilihannya.
  Future<void> setAppSort(AppSortMode mode) async {
    appSort = mode;
    _applyAppFilter();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefsKeys.appSort, mode.name);
  }

  List<AppInfoModel> get favoriteApps => installedApps
      .where((a) => favoritePackages.contains(a.packageName))
      .toList();

  void setIncludeSystemApps(bool v) {
    includeSystemApps = v;
    refreshApps();
  }

  Future<void> toggleFavoritePackage(String packageName) async {
    if (favoritePackages.contains(packageName)) {
      favoritePackages.remove(packageName);
    } else {
      favoritePackages.add(packageName);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      PrefsKeys.favoritePackages,
      favoritePackages.toList(),
    );
    _applyAppFilter();
    notifyListeners();
  }

  Future<void> setClearCookiesEachSession(bool v) async {
    clearCookiesEachSession = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.clearCookiesEachSession, v);
    notifyListeners();
  }

  Future<void> setSearchEngine(SearchEngine e) async {
    searchEngine = e.name;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefsKeys.searchEngine, e.name);
    notifyListeners();
  }

  Future<void> setDesktopModeDefault(bool v) async {
    desktopModeDefault = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.desktopModeDefault, v);
    notifyListeners();
  }

  Future<void> setActiveProfile(String id) async {
    await _profileService.setActiveId(id);
    activeProfile = profiles.firstWhere(
      (p) => p.id == id,
      orElse: () => profiles.first,
    );
    notifyListeners();
  }

  Future<void> saveProfile(IdentityProfile p) async {
    await _profileService.update(p);
    profiles = await _profileService.loadAll();
    if (activeProfile?.id == p.id) {
      activeProfile = p.sanitized();
    }
    notifyListeners();
  }

  Future<IdentityProfile> createProfile({String name = 'Profil Baru'}) async {
    final p = await _profileService.create(name: name);
    profiles = await _profileService.loadAll();
    notifyListeners();
    return p;
  }

  Future<void> deleteProfile(String id) async {
    await _profileService.delete(id);
    profiles = await _profileService.loadAll();
    activeProfile = await _profileService.getActive();
    notifyListeners();
  }

  /// Export semua profil sebagai JSON string.
  /// Cadangan profil, skenario, dan daftar proxy. Tanpa kata sandi proxy:
  /// string proxy profil dibersihkan dari user:pass@, dan kredensial tidak pernah di-JSON.
  String exportProfilesJson() {
    AppLog.add(AppLogLevel.info, 'profil',
        'Cadangan dibuat: profil, skenario, dan proxy (tanpa kata sandi)');
    return const JsonEncoder.withIndent('  ').convert({
      'wrt_profiles_version': kBackupVersion,
      'wrt_backup_version': kBackupVersion,
      'exported_at': DateTime.now().toIso8601String(),
      'catatan': kBackupNote,
      'profiles': [
        for (final p in profiles) {...p.toJson(), 'proxy': stripProxyUserinfo(p.proxy)},
      ],
      'scenarios': [for (final s in scenarios) s.toJson()],
      'proxies': [for (final p in proxies) proxyToBackup(p)],
    });
  }

  /// Pratinjau pemulihan cadangan: apa yang akan baru, ditimpa, dan kredensial
  /// proxy mana yang akan dihapus. Tidak mengubah data apa pun.
  Future<BackupPreview> previewBackupJson(String raw) async {
    final existing = await _profileService.loadAll();
    return analyzeBackup(
      raw,
      profileIds: {for (final p in existing) p.id},
      scenarioIds: {for (final s in scenarios) s.id},
      proxies: proxies,
    );
  }

  /// Import profil dari JSON (merge by id).
  Future<BackupImportResult> importProfilesJson(String raw) async {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Format JSON tidak dikenali');
    }
    final list = decoded['profiles'];
    if (list is! List) {
      throw const FormatException('Field profiles tidak ada');
    }
    var count = 0;
    var all = await _profileService.loadAll();
    for (final item in list) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      // Profil tanpa id dianggap profil baru; jangan sampai menimpa profil
      // 'default' lewat id bawaan.
      final rawId = map['id'];
      if (rawId is! String || rawId.trim().isEmpty) {
        map['id'] = _profileService.newId();
      }
      // Kata sandi tidak pernah diterima dari cadangan, meski ada di berkas yang diedit.
      if (map['proxy'] is String) {
        map['proxy'] = stripProxyUserinfo(map['proxy'] as String);
      }
      final IdentityProfile incoming;
      try {
        incoming = IdentityProfile.fromJson(map).sanitized();
      } catch (_) {
        continue; // satu entri rusak tidak membatalkan seluruh impor
      }
      final idx = all.indexWhere((e) => e.id == incoming.id);
      if (idx >= 0) {
        all[idx] = incoming;
      } else {
        all.add(incoming);
      }
      count++;
    }
    await _profileService.saveAll(all);
    profiles = await _profileService.loadAll();
    activeProfile = await _profileService.getActive();

    // Skenario dan proxy hanya ada di cadangan versi 2; versi lama tidak punya field ini.
    var scen = 0;
    final importedScen = <String>{};
    final rawScen = decoded['scenarios'];
    if (rawScen is List) {
      final next = [...scenarios];
      for (final item in rawScen) {
        if (item is! Map) continue;
        final ScenarioPreset p;
        try {
          p = ScenarioPreset.fromJson(Map<String, dynamic>.from(item));
        } catch (_) {
          continue;
        }
        if (p.id.isEmpty) continue;
        final i = next.indexWhere((e) => e.id == p.id);
        if (i >= 0) {
          next[i] = p;
        } else {
          next.add(p);
        }
        importedScen.add(p.id);
        scen++;
      }
      scenarios = next;
      await _persistScenarios();
    }

    var px = 0, pxNeedPw = 0, pxReset = 0;
    final rawProx = decoded['proxies'];
    if (rawProx is List) {
      final next = [...proxies];
      for (final item in rawProx) {
        if (item is! Map) continue;
        final e = proxyFromBackup(Map<String, dynamic>.from(item), _profileService.newId);
        if (e == null) continue;
        final i = next.indexWhere((x) => x.id == e.id);
        if (i >= 0) {
          // Tujuan proxy berubah: kredensial lama tidak boleh ikut terkirim ke
          // host lain (cadangan yang dimanipulasi). Hapus, pengguna isi ulang.
          final o = next[i];
          if (proxyDestinationChanged(o, e)) {
            await proxyStore.deleteCredentials(o.id);
            pxReset++;
          }
          next[i] = e;
        } else {
          next.add(e);
        }
        px++;
        // Kredensial tidak ikut cadangan: tandai bila belum ada di penyimpanan lokal.
        if (e.hasAuth && (await proxyStore.credentials(e.id)) == null) pxNeedPw++;
      }
      proxies = next;
      await _persistProxies();
    }

    // Skenario yang merujuk proxy yang tidak ada (di cadangan maupun lokal).
    final proxyIds = {for (final p in proxies) p.id};
    final missing = [
      for (final s in scenarios)
        if (importedScen.contains(s.id) && s.proxyId.isNotEmpty && !proxyIds.contains(s.proxyId)) s,
    ].length;

    final result = BackupImportResult(
      profiles: count,
      scenarios: scen,
      proxies: px,
      proxiesNeedPassword: pxNeedPw,
      proxiesCredentialsReset: pxReset,
      scenariosMissingProxy: missing,
    );
    AppLog.add(AppLogLevel.info, 'profil', 'Pemulihan cadangan: ${result.summary}');
    notifyListeners();
    return result;
  }

  Future<void> addHistory({required String url, String? title}) async {
    await _historyService.add(
      url: url,
      title: title,
      profileId: activeProfile?.id,
    );
    history = await _historyService.load();
    notifyListeners();
  }

  Future<void> toggleFavorite(String id) async {
    await _historyService.toggleFavorite(id);
    history = await _historyService.load();
    notifyListeners();
  }

  Future<void> removeHistory(String id) async {
    await _historyService.remove(id);
    history = await _historyService.load();
    notifyListeners();
  }

  Future<void> clearHistory() async {
    await _historyService.clear();
    history = [];
    notifyListeners();
  }

  List<UrlHistoryEntry> urlSuggestions(String query) {
    // Hanya riwayat profil aktif: riwayat satu profil tidak boleh muncul di profil lain.
    return Omnibox.rankSuggestions(history, query, profileId: activeProfile?.id);
  }

  void setPendingSharedUrl(String? url) {
    pendingSharedUrl = url;
    notifyListeners();
  }

  void consumePendingSharedUrl() {
    pendingSharedUrl = null;
  }

  Future<void> setThemeMode(String mode) async {
    if (mode != 'system' && mode != 'light' && mode != 'dark') return;
    themeMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefsKeys.themeMode, mode);
    notifyListeners();
  }

  Future<void> setThemePalette(String palette) async {
    const supported = {
      'orange',
      'aqua',
      'violet',
      'forest',
      'rose',
      'ocean',
      'amber'
    };
    if (!supported.contains(palette)) return;
    themePalette = palette;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefsKeys.themePalette, palette);
    notifyListeners();
  }

  /// Panel Kopilot tetap di layar utama (true) atau diciutkan (false).
  /// Tidak disimpan: selalu terbuka saat aplikasi dibuka.
  bool copilotDocked = true;
  void setCopilotDocked(bool v) {
    copilotDocked = v;
    notifyListeners();
  }

  Future<void> setCopilotEnabled(bool v) async {
    copilotEnabled = v;
    if (!v) copilot.stop();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.copilotEnabled, v);
    notifyListeners();
    await NativeBridge.setAiEnabled(v);
  }

  Future<void> setAiReadScreen(bool v) async {
    aiReadScreen = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.aiReadScreen, v);
    notifyListeners();
    await NativeBridge.setAiReadScreen(v);
  }

  Future<void> setAiAgent(bool v) async {
    aiAgent = v;
    if (!v) {
      aiAgentAuto = false;
      aiAgentSettings = false;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.aiAgent, v);
    await prefs.setBool(PrefsKeys.aiAgentAuto, aiAgentAuto);
    await prefs.setBool(PrefsKeys.aiAgentSettings, aiAgentSettings);
    notifyListeners();
    await _pushAgentFlags();
  }

  Future<void> _pushAgentFlags() => NativeBridge.setAiAgent(
        agent: aiAgent,
        auto: aiAgentAuto,
        settings: aiAgentSettings,
      );

  /// Menyalakan Mode Pengaturan mematikan mode otomatis: semua langkah ditanya.
  Future<void> setAiAgentSettings(bool v) async {
    aiAgentSettings = aiAgent && v;
    if (aiAgentSettings) aiAgentAuto = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.aiAgentSettings, aiAgentSettings);
    await prefs.setBool(PrefsKeys.aiAgentAuto, aiAgentAuto);
    notifyListeners();
    await _pushAgentFlags();
  }

  Future<void> setOwnedSites(List<String> v) async {
    ownedSites = v
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(PrefsKeys.ownedSites, ownedSites);
  }

  Future<void> setAiAgentAuto(bool v) async {
    aiAgentAuto = aiAgent && v;
    if (aiAgentAuto) aiAgentSettings = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.aiAgentAuto, aiAgentAuto);
    await prefs.setBool(PrefsKeys.aiAgentSettings, aiAgentSettings);
    notifyListeners();
    await _pushAgentFlags();
  }

  /// Kirim saklar, izin baca layar, API key, dan model ke panel AI melayang.
  Future<void> pushAiConfig() async {
    // Penyedia cadangan: provider lain (bukan utama, bukan Worker) yang kuncinya sudah disimpan.
    // Dipakai native bila penyedia utama gagal (kunci ditolak, saldo habis, gangguan berulang).
    AiProvider? fb;
    for (final p in AiProvider.values) {
      if (p == aiProvider || p == AiProvider.cloudflareWorker) continue;
      if (aiKeyFor(p).trim().isNotEmpty) {
        fb = p;
        break;
      }
    }
    await NativeBridge.setAiConfig(
      fallbackProvider: fb?.id ?? '',
      fallbackKey: fb == null ? '' : aiKeyFor(fb),
      fallbackModel: fb?.defaultModel ?? '',
      enabled: copilotEnabled,
      readScreen: aiReadScreen,
      key: aiKey,
      model: aiModel,
      provider: aiProviderId,
      workerEndpoint: aiWorkerEndpoint,
    );
    await _pushAgentFlags();
  }

  /// Saklar AI ditekan di tombol melayang (di luar app).
  Future<void> _onNativeAiToggled(bool v) async {
    if (v == copilotEnabled) return;
    copilotEnabled = v;
    if (!v) copilot.stop();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.copilotEnabled, v);
    notifyListeners();
  }

  /// Panggil saat app kembali di depan: ambil saklar AI yang mungkin diubah
  /// lewat tombol melayang ketika app tidak aktif.
  Future<void> syncAiFromNative() async {
    final st = await NativeBridge.aiState();
    final e = st['enabled'];
    if (e is bool) await _onNativeAiToggled(e);
    await _adoptNativeAgentState(st);
  }

  /// Satu-satunya jalan menerima izin agen dari native (Mode Agen, otomatis, Pengaturan, Pro).
  /// Native yang menegakkan izin itu (lihat AiAgent.kt), jadi native yang jadi sumber kebenaran:
  /// menu AICC bisa mematikan mode otomatis atau menyalakan Kendali Penuh, dan salinan di Flutter
  /// harus ikut. Sebelumnya mode otomatis tidak diikuti sehingga Flutter bisa menjalankan langkah
  /// tanpa tanya padahal native sudah mematikannya, lalu menimpanya kembali lewat pushAiConfig.
  /// Mengembalikan true bila ada yang berubah.
  Future<bool> _adoptNativeAgentState(Map<String, dynamic> st) async {
    final ag = st['agent'];
    final ags = st['agentSettings'];
    final au = st['agentAuto'];
    final pro = st['pro'];
    var changed = false;
    if (pro is bool && pro != aiPro) {
      aiPro = pro;
      changed = true;
    }
    if (ag is bool && ags is bool) {
      final settings = ag && ags;
      // Native lama belum mengirim agentAuto: pertahankan salinan lokal, tetapi tetap tunduk pada aturan.
      final auto = !settings && ag && (au is bool ? au : aiAgentAuto);
      if (ag != aiAgent || settings != aiAgentSettings || auto != aiAgentAuto) {
        aiAgent = ag;
        aiAgentSettings = settings;
        aiAgentAuto = auto;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(PrefsKeys.aiAgent, aiAgent);
        await prefs.setBool(PrefsKeys.aiAgentSettings, aiAgentSettings);
        await prefs.setBool(PrefsKeys.aiAgentAuto, aiAgentAuto);
        changed = true;
      }
    }
    if (changed) notifyListeners();
    return changed;
  }

  Future<void> setRecordEnabled(bool v) async {
    recordEnabled = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.recordEnabled, v);
    notifyListeners();
  }

  Future<void> setHarEnabled(bool v) async {
    harEnabled = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.harEnabled, v);
    notifyListeners();
  }

  Future<void> setIpGuardEnabled(bool v) async {
    ipGuardEnabled = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.ipGuard, v);
    notifyListeners();
  }

  Future<void> setAutoApplyProfile(bool v) async {
    autoApplyProfile = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.autoApplyProfile, v);
    notifyListeners();
  }

  Future<void> setAiConfig({
    required String provider,
    required String key,
    required String model,
    String workerEndpoint = '',
  }) async {
    final selected = AiProviderDetails.fromId(provider);
    aiProviderId = selected.id;
    final providerKey = key.trim();
    aiModel = model.trim().isEmpty ? selected.defaultModel : model.trim();
    aiWorkerEndpoint = workerEndpoint.trim();
    final prefs = await SharedPreferences.getInstance();
    final secureKey = '$_aiKeySecureStoragePrefix$aiProviderId';
    if (providerKey.isEmpty) {
      _aiKeys.remove(aiProviderId);
      await _secureStorage.delete(key: secureKey);
    } else {
      _aiKeys[aiProviderId] = providerKey;
      await _secureStorage.write(key: secureKey, value: providerKey);
    }
    await prefs.remove(PrefsKeys.openRouterKey);
    await prefs.remove(PrefsKeys.openRouterModel);
    await prefs.setString(PrefsKeys.aiProvider, aiProviderId);
    await prefs.setString(PrefsKeys.aiModel, aiModel);
    await prefs.setString(PrefsKeys.aiWorkerEndpoint, aiWorkerEndpoint);
    notifyListeners();
    await pushAiConfig();
  }

  Future<void> setSplashMode(String mode) async {
    if (!const {'auto', 'full', 'short', 'off'}.contains(mode)) return;
    splashMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefsKeys.splashMode, mode);
    notifyListeners();
  }

  Future<void> setAutoStatusOverlay(bool v) async {
    autoStatusOverlay = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.autoStatusOverlay, v);
    notifyListeners();
  }

  // ---- Setting profil perangkat ----
  Future<void> setDeviceProfile(DeviceProfile p) async {
    deviceProfile = p.trimmed();
    await _deviceProfileService.save(deviceProfile);
    ipHistory = pushIpHistory(ipHistory, deviceProfile.ip);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(PrefsKeys.ipHistory, jsonEncode(ipHistory));
    } catch (_) {
      // Riwayat hanyalah kemudahan; profil sudah tersimpan.
    }
    notifyListeners();
    try {
      await _pushOverlayDevice();
    } catch (_) {
      // Badge overlay hanyalah tampilan; profil sudah tersimpan.
    }
  }

  /// Nama perangkat kustom -> badge W Engine di atas layar. Nama yang tidak valid
  /// (kosong / karakter tidak aman) tidak dikirim; badge lalu memakai nama model ponsel.
  Future<void> _pushOverlayDevice() async {
    final n = deviceProfile.name;
    await NativeBridge.setOverlayDevice(
        DeviceProfile.nameError(n) == null ? n.trim() : '');
  }

  Future<void> removeIpHistory(String ip) async {
    ipHistory = ipHistory.where((e) => e != ip).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefsKeys.ipHistory, jsonEncode(ipHistory));
    notifyListeners();
  }

  // ---- Setting jaringan (proxy / IP + DNS publik, VPN lokal) ----
  Future<void> setNetworkSetup(NetworkSetup s) async {
    networkSetup = s;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefsKeys.networkSetup, s.toJsonString());
    notifyListeners();
  }

  /// Mematikan VPN lokal (aman dipanggil walau tidak menyala).
  Future<void> stopNetworkVpn() async {
    await NativeBridge.vpnStop();
    notifyListeners();
  }

  /// Menerapkan [networkSetup]:
  /// - Proxy pilihan dipasang di profil identitas aktif, jadi WRT Web memakainya
  ///   (semua skema proxy, termasuk yang berlogin).
  /// - Mode VPN + SOCKS5: tun2socks meneruskan rute IPv4/IPv6 melalui SOCKS5.
  /// - Proxy lain: jalur lama (DNS IPv4 UDP/53 + proxy HTTP sistem bila cocok).
  /// - Mode tanpa VPN: VPN dimatikan; DNS tidak bisa diubah per aplikasi.
  /// Hasilnya jujur: apa yang berlaku dan apa yang tidak.
  Future<NetworkApplyResult> applyNetworkSetup() async {
    final s = networkSetup;
    final done = <String>[];
    final notes = <String>[];

    final dnsErr = s.dnsError;
    if (dnsErr != null) return NetworkApplyResult(ok: false, notes: [dnsErr]);

    final entry = s.proxyId.isEmpty
        ? null
        : proxies.where((e) => e.id == s.proxyId).firstOrNull;
    if (s.proxyId.isNotEmpty && entry == null) {
      return const NetworkApplyResult(
        ok: false,
        notes: ['Proxy pilihan sudah tidak ada di Daftar proxy. Pilih lagi.'],
      );
    }
    if (entry != null && !entry.enabled) {
      notes.add('Proxy "${entry.label}" sedang dinonaktifkan di Daftar proxy, '
          'jadi WRT Web memakai proxy lain / tidak memakainya.');
    }

    // 1. WRT Web: proxy lewat profil identitas aktif.
    final base = activeProfile;
    if (base == null) {
      notes.add(
          'Belum ada profil identitas aktif, jadi proxy belum dipasang di WRT Web.');
    } else {
      await saveProfile(base.copyWith(proxyId: s.proxyId, proxy: ''));
      done.add(entry == null
          ? 'WRT Web: tanpa proxy.'
          : 'WRT Web: memakai proxy ${entry.label}.');
    }

    // 2. Mode jaringan.
    if (s.mode == NetworkMode.webview) {
      await NativeBridge.vpnStop();
      done.add('Tanpa VPN: proxy hanya berlaku di WRT Web.');
      notes.add(
          'Aplikasi lain tetap memakai IP dan DNS jaringan biasa. Untuk DNS '
          'tanpa VPN, atur Private DNS di pengaturan HP.');
      return NetworkApplyResult(ok: true, done: done, notes: notes);
    }

    final granted = await NativeBridge.vpnPrepare();
    if (!granted) {
      notes.add('Izin VPN tidak diberikan, jadi VPN lokal tidak menyala.');
      return NetworkApplyResult(ok: false, done: done, notes: notes);
    }
    final fullTunnel = usesTun2SocksFullTunnel(entry);
    ProxyCredentials? tunnelCredentials;
    if (fullTunnel && entry!.hasAuth) {
      tunnelCredentials = await proxyStore.credentials(entry.id);
      if (tunnelCredentials == null) {
        await NativeBridge.vpnStop();
        return NetworkApplyResult(
          ok: false,
          done: done,
          notes: const [
            'Kredensial SOCKS5 tidak ditemukan di penyimpanan aman. Simpan ulang login proxy lalu coba lagi.',
          ],
        );
      }
    }
    String proxyHost = '';
    var proxyPort = 0;
    if (entry != null && entry.enabled) {
      if (fullTunnel) {
        proxyHost = entry.host;
        proxyPort = entry.port;
      } else {
        final problem = vpnProxyProblem(entry);
        if (problem == null) {
          proxyHost = entry.host;
          proxyPort = entry.port;
        } else {
          notes.add(problem);
        }
      }
    }
    try {
      final accepted = await NativeBridge.vpnStart(
        dns: s.dnsServers,
        proxyHost: proxyHost,
        proxyPort: proxyPort,
        fullTunnel: fullTunnel,
        proxyUsername: tunnelCredentials?.username ?? '',
        proxyPassword: tunnelCredentials?.password ?? '',
      );
      if (!accepted) {
        await NativeBridge.vpnStop();
        notes.add('Permintaan menyalakan layanan VPN ditolak Android.');
        return NetworkApplyResult(ok: false, done: done, notes: notes);
      }
    } on PlatformException catch (e) {
      await NativeBridge.vpnStop();
      notes.add('VPN gagal menyala: ${e.message ?? e.code}');
      return NetworkApplyResult(ok: false, done: done, notes: notes);
    }
    Map<String, dynamic> st = {};
    for (var i = 0; i < 8; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      st = await NativeBridge.vpnStatus();
      if (st['running'] == true || st['error'] != null) break;
    }
    notifyListeners();
    if (st['running'] != true) {
      notes.add(
          'VPN gagal menyala: ${st['error'] ?? 'tidak ada respons dari layanan VPN'}');
      return NetworkApplyResult(ok: false, done: done, notes: notes);
    }
    if (fullTunnel) {
      done.add(
          'Terowongan penuh tun2socks menyala melalui SOCKS5 $proxyHost:$proxyPort. '
          'Rute IPv4 dan IPv6 aplikasi diteruskan melalui proxy.');
      notes.add(
          'Aplikasi WRT sendiri dikecualikan untuk mencegah koneksi ke proxy '
          'berputar kembali ke VPN. UDP perlu didukung server SOCKS5; bila tidak, '
          'aplikasi yang mengandalkan UDP dapat gagal tersambung. Ping/ICMP tidak '
          'diteruskan dan akses ke jaringan lokal mungkin tidak tersedia.');
    } else {
      done.add(
          'VPN lokal menyala. DNS ${s.dnsServers.join(', ')} dipakai untuk '
          'kueri DNS IPv4 UDP/53 yang diarahkan ke DNS VPN.');
    }
    if (!fullTunnel && proxyHost.isNotEmpty) {
      if (st['proxy'] != null) {
        done.add('Proxy sistem: $proxyHost:$proxyPort.');
        notes.add(
            'Hanya aplikasi yang mengikuti proxy sistem yang ikut berubah IP-nya '
            '(mis. Chrome). Aplikasi yang mengabaikannya tetap memakai IP biasa.');
      } else {
        notes.add(
            'Proxy sistem butuh Android 10 ke atas, jadi hanya WRT Web yang '
            'memakai proxy.');
      }
    }
    if (!fullTunnel) {
      notes.add(
          'Bila "Private DNS" HP diset ke nama host tertentu, pengaturan itu '
          'mengalahkan DNS di sini. Ubah ke Mati atau Otomatis.');
      notes.add(
          'DNS lewat TCP/53 dan IPv6 belum ditangani. VPN lokal ini bukan '
          'terowongan penuh untuk seluruh lalu lintas aplikasi. Pilih proxy SOCKS5 '
          'agar tun2socks meneruskan rute IPv4/IPv6.');
    }
    return NetworkApplyResult(ok: true, done: done, notes: notes);
  }

  static bool _sameCoord(Object? v, double b) =>
      v is num && (v.toDouble() - b).abs() < 1e-6;

  /// "Terapkan ke semua": satu tombol untuk Setting profil.
  /// - WRT Web: lokasi profil jadi lokasi aktif (nama perangkat sudah dipakai
  ///   otomatis lewat [effectiveWebSession]).
  /// - GPS sistem: lokasi tiruan dinyalakan/dipindah ke titik profil, sehingga
  ///   WRT Droid dan aplikasi lain yang membaca GPS ikut melihatnya.
  /// - IP aplikasi lain: bila IP kunci publik belum keluar dari ponsel, VPN
  ///   penuh dinyalakan lewat proxy SOCKS5 yang sudah terbukti keluar dengan
  ///   IP itu (lihat [_alignDeviceIpViaVpn]). WRT Web memakai proxy yang sama.
  /// Mengembalikan laporan jujur tentang apa yang berlaku dan apa yang tidak.
  Future<ApplyReport> applyDeviceProfileEverywhere() async {
    final p = deviceProfile;
    final loc = p.webLocation;
    var gps = GpsOutcome.skipped;
    var gpsError = '';
    if (loc != null) {
      await setActiveLocation(loc);
      try {
        // Sudah aktif di titik yang sama: jangan mulai ulang (tidak menumpuk
        // riwayat sesi tiap kali aplikasi dibuka).
        final before = await NativeBridge.mockLocationStatus();
        if (before['active'] == true &&
            _sameCoord(before['lat'], loc.lat) &&
            _sameCoord(before['lng'], loc.lng)) {
          gps = GpsOutcome.active;
        } else {
          await NativeBridge.startMockLocation(loc.lat, loc.lng,
              accuracy: loc.accuracy);
          await startMockSession(loc);
          await Future.delayed(const Duration(milliseconds: 500));
          final st = await NativeBridge.mockLocationStatus();
          gps =
              st['active'] == true ? GpsOutcome.active : GpsOutcome.notSelected;
        }
      } on PlatformException catch (e) {
        gps = GpsOutcome.failed;
        gpsError = e.message ?? e.code;
      } catch (e) {
        gps = GpsOutcome.failed;
        gpsError = '$e';
      }
    }
    // IP untuk aplikasi lain: disamakan dengan IP kunci lewat VPN penuh bila
    // perlu (lihat _alignDeviceIpViaVpn). Tanpa IP kunci publik, IP ponsel
    // tetap diukur bila profil punya koordinat.
    final align = await _alignDeviceIpViaVpn(p);
    var deviceExit = align.exit;
    if (deviceExit == null && p.hasCoords) {
      deviceExit = await measureDeviceExitIp();
    }
    final ap = activeProfile;
    final proxyOn =
        ap != null && (ap.proxy.trim().isNotEmpty || ap.proxyId.isNotEmpty);
    return buildApplyReport(
      profile: p,
      gps: gps,
      gpsError: gpsError,
      proxyActive: proxyOn,
      deviceExit: deviceExit,
      vpnItem: align.item,
      viaVpn: align.viaVpn,
    );
  }

  /// IP yang dilihat aplikasi lain sekarang: lewat VPN penuh [live] bila ada
  /// (diukur lewat proxy-nya), atau IP jaringan ponsel biasa.
  Future<IpResult> _exitSeenFor(
    ProxyEntry? live,
    Map<String, ProxyCredentials> creds,
  ) =>
      live != null ? _measureThroughProxy(live, creds) : measureDeviceExitIp();

  /// VPN penuh (SOCKS5) yang sedang menyala, bila ada.
  Future<ProxyEntry?> _liveFullTunnelEntry() async {
    try {
      final st = await NativeBridge.vpnStatus();
      final proxy = st['proxy'];
      if (st['running'] != true ||
          st['fullTunnel'] != true ||
          proxy is! String) {
        return null;
      }
      return proxies
          .where((e) =>
              usesTun2SocksFullTunnel(e) && '${e.host}:${e.port}' == proxy)
          .firstOrNull;
    } catch (_) {
      return null;
    }
  }

  /// IP keluar lewat proxy [e]. Kredensial login dipasang sementara.
  Future<IpResult> _measureThroughProxy(
    ProxyEntry e,
    Map<String, ProxyCredentials> creds,
  ) async {
    ProxyAuth.use(ResolvedProxy(
      rule: e.rule,
      host: e.host,
      port: e.port,
      credentials: creds[e.id],
      entryId: e.id,
      label: e.label,
    ));
    try {
      return await measureDeviceExitIpViaProxy(e.rule);
    } finally {
      ProxyAuth.clear();
    }
  }

  /// Menyalakan VPN penuh ke [c] lewat jalur "Setup jaringan & proxy", termasuk
  /// izin VPN dari sistem. Bila gagal, pengaturan jaringan dikembalikan.
  Future<NetworkApplyResult> _startDeviceVpn(ProxyEntry c) async {
    final prev = networkSetup;
    await setNetworkSetup(prev.copyWith(mode: NetworkMode.vpn, proxyId: c.id));
    final r = await applyNetworkSetup();
    if (!r.ok) await setNetworkSetup(prev);
    return r;
  }

  static int _proxyLatency(ProxyEntry e) => e.traceMs ?? e.tcpMs ?? 0x7fffffff;

  static String _noProxyHint(String key) =>
      'Belum ada proxy SOCKS5 yang sudah terbukti keluar dengan IP $key. '
      'Tes proxy di Daftar proxy, atau pakai IP kunci lain.';

  /// Menyamakan IP yang dilihat aplikasi lain dengan IP kunci profil.
  ///
  /// Aplikasi lain hanya berganti IP lewat VPN penuh (SOCKS5). Urutannya:
  /// 1) IP yang sekarang dilihat aplikasi lain diukur: lewat proxy VPN bila
  ///    sudah menyala, karena WRT sendiri dikecualikan dari VPN;
  /// 2) bila belum sama, dicari proxy SOCKS5 yang tes terakhirnya keluar
  ///    dengan IP kunci, diuji ulang, lalu VPN penuh dinyalakan ke proxy itu;
  /// 3) bila gagal, VPN dibiarkan apa adanya dan butir menjelaskan langkahnya.
  /// Tanpa IP kunci publik tidak ada yang disamakan (item dan exit null).
  Future<({ApplyItem? item, bool viaVpn, IpResult? exit})>
      _alignDeviceIpViaVpn(DeviceProfile p) async {
    if (!isPublicIp(p.ip)) return (item: null, viaVpn: false, exit: null);
    const t = kDeviceVpnTarget;
    final key = p.ip.trim();
    final creds = await proxyCredentialsMap();

    final live = await _liveFullTunnelEntry();
    final liveId = live?.id;
    var seen = await _exitSeenFor(live, creds);
    if (seen.ok && sameIp(seen.ip!, key)) {
      return (
        item: live == null
            ? null
            : ApplyItem(
                t,
                ApplyStatus.applied,
                'VPN penuh lewat ${live.label} sudah menyala dan keluar dengan '
                    'IP kunci $key.',
              ),
        viaVpn: live != null,
        exit: seen,
      );
    }

    // Kandidat: VPN yang sedang menyala (sudah diukur di atas, jadi dilewati
    // di loop), lalu proxy SOCKS5 yang tes terakhirnya keluar dengan IP kunci,
    // tercepat dulu. Dibatasi dua agar pemeriksaan tidak terlalu lama.
    final others = proxies
        .where((e) =>
            e.id != liveId &&
            usesTun2SocksFullTunnel(e) &&
            (e.exitIp ?? '').trim().isNotEmpty &&
            sameIp(e.exitIp!, key))
        .toList()
      ..sort((a, b) => _proxyLatency(a).compareTo(_proxyLatency(b)));
    final candidates = [if (live != null) live, ...others].take(2).toList();

    String? problem;
    var attempted = false;
    for (final c in candidates) {
      if (c.id == liveId) continue; // sudah diukur dan tidak cocok
      final ex = await _measureThroughProxy(c, creds);
      if (!ex.ok) {
        problem =
            'Proxy ${c.label} tidak bisa diuji (${ex.error ?? 'tanpa respons'}).';
        continue;
      }
      if (!sameIp(ex.ip!, key)) {
        problem = 'Proxy ${c.label} keluar dengan IP ${ex.ip}, bukan $key.';
        continue;
      }
      attempted = true;
      final r = await _startDeviceVpn(c);
      if (r.ok) {
        return (
          item: ApplyItem(
            t,
            ApplyStatus.applied,
            'VPN penuh lewat ${c.label} menyala. Aplikasi lain keluar dengan '
                'IP kunci $key.',
          ),
          viaVpn: true,
          exit: ex,
        );
      }
      problem =
          r.notes.isEmpty ? 'VPN ${c.label} belum menyala.' : r.notes.first;
    }

    // Gagal. Bila VPN sempat diubah, ukur ulang supaya laporan jujur.
    if (attempted) {
      final nowLive = await _liveFullTunnelEntry();
      seen = await _exitSeenFor(nowLive, creds);
      return (
        item: ApplyItem(
            t, ApplyStatus.needsAction, problem ?? _noProxyHint(key)),
        viaVpn: nowLive != null,
        exit: seen,
      );
    }
    return (
      item: ApplyItem(t, ApplyStatus.needsAction, problem ?? _noProxyHint(key)),
      viaVpn: live != null,
      exit: seen,
    );
  }

  // ---- Lokasi custom ----
  Future<void> setActiveLocation(ActiveLocation? a,
      {bool keepScenario = false}) async {
    activeLocation = a;
    await _locationService.saveActive(a);
    unawaited(AppLog.add(AppLogLevel.info, 'lokasi',
        a == null ? 'Lokasi kustom dinonaktifkan' : 'Lokasi kustom diubah'));
    // Lokasi diubah manual di luar skenario: skenario tidak lagi berlaku utuh.
    final sc = activeScenario;
    if (!keepScenario &&
        sc != null &&
        (a == null || a.lat != sc.lat || a.lng != sc.lng)) {
      await clearScenario();
    }
    notifyListeners();
  }

  Future<SavedLocation> addSavedLocation(
      String name, double lat, double lng) async {
    final item = await _locationService.add(name, lat, lng);
    unawaited(AppLog.add(AppLogLevel.info, 'lokasi', 'Lokasi tersimpan ditambahkan'));
    savedLocations = await _locationService.loadSaved();
    notifyListeners();
    return item;
  }

  Future<void> toggleSavedFavorite(String id) async {
    final i = savedLocations.indexWhere((e) => e.id == id);
    if (i < 0) return;
    await _locationService.setFavorite(id, !savedLocations[i].favorite);
    savedLocations = await _locationService.loadSaved();
    notifyListeners();
  }

  Future<void> removeSavedLocation(String id) async {
    await _locationService.remove(id);
    unawaited(AppLog.add(AppLogLevel.info, 'lokasi', 'Lokasi tersimpan dihapus'));
    savedLocations = await _locationService.loadSaved();
    notifyListeners();
  }

  void setStatus(String? msg) {
    statusMessage = msg;
    notifyListeners();
  }

  void clearError() {
    errorMessage = null;
    notifyListeners();
  }

  // ---- Daftar proxy ----
  Future<void> _persistProxies() async {
    await proxyStore.save(proxies);
    notifyListeners();
  }

  /// Simpan/ubah entri. [creds] null = pertahankan kredensial kecuali tujuan
  /// berubah; kredensial kosong = hapus. Kata sandi hanya ke penyimpanan terenkripsi.
  Future<ProxyEntry> saveProxyEntry(ProxyEntry e,
      {ProxyCredentials? creds}) async {
    var entry = e;
    if (entry.id.isEmpty) {
      entry = ProxyEntry(
        id: const Uuid().v4(),
        name: e.name,
        scheme: e.scheme,
        host: e.host,
        port: e.port,
        enabled: e.enabled,
      );
    }
    if (creds != null) {
      if (creds.isEmpty) {
        await proxyStore.deleteCredentials(entry.id);
        entry = entry.copyWith(hasAuth: false);
      } else {
        await proxyStore.saveCredentials(entry.id, creds);
        entry = entry.copyWith(hasAuth: true);
      }
    }
    final i = proxies.indexWhere((x) => x.id == entry.id);
    final isNew = i < 0;
    // Mengubah alamat membuat hasil tes lama tidak berlaku.
    if (i >= 0) {
      final old = proxies[i];
      final moved = proxyDestinationChanged(old, entry);
      // Jangan biarkan user/pass lama terkirim ke server tujuan baru. Bila
      // pengguna memberi kredensial pada simpanan yang sama, itu kredensial baru.
      if (moved && creds == null) {
        await proxyStore.deleteCredentials(old.id);
        entry = entry.copyWith(hasAuth: false);
      }
      proxies[i] = moved ? entry.copyWith(clearHealth: true) : entry;
    } else {
      proxies.add(entry);
    }
    await _persistProxies();
    unawaited(AppLog.add(AppLogLevel.info, 'proxy',
        isNew ? 'Entri proxy ditambahkan' : 'Entri proxy diperbarui'));
    return entry;
  }

  Future<void> removeProxyEntry(String id) async {
    proxies.removeWhere((e) => e.id == id);
    await proxyStore.deleteCredentials(id);
    await _persistProxies();
    unawaited(AppLog.add(AppLogLevel.info, 'proxy', 'Entri proxy dan kredensialnya dihapus'));
  }

  Future<void> reorderProxies(int from, int to) async {
    if (to > from) to -= 1;
    final item = proxies.removeAt(from);
    proxies.insert(to, item);
    await _persistProxies();
  }

  Future<void> setProxyEnabled(String id, bool v) async {
    final i = proxies.indexWhere((e) => e.id == id);
    if (i < 0) return;
    proxies[i] = proxies[i].copyWith(enabled: v);
    await _persistProxies();
  }

  Future<void> setProxyFailover(bool v) async {
    proxyFailover = v;
    await proxyStore.saveFailover(v);
    notifyListeners();
  }

  /// Catat hasil tes. Mengembalikan true bila proxy BARU saja ditandai mati
  /// (tes gagal yang membuat jumlah kegagalan berturut-turut mencapai batas).
  Future<bool> recordProxyHealth(
    String id, {
    required bool ok,
    int? tcpMs,
    int? traceMs,
    String? ip,
    String? country,
    String? error,
  }) async {
    final i = proxies.indexWhere((e) => e.id == id);
    if (i < 0) return false;
    final old = proxies[i];
    final streak = ok ? 0 : old.failStreak + 1;
    if (ok) {
      AppLog.add(AppLogLevel.info, 'proxy',
          'Tes ${old.label}: berfungsi${traceMs != null ? ' (muat $traceMs ms)' : ''}');
    } else {
      AppLog.add(AppLogLevel.warn, 'proxy',
          'Tes ${old.label} gagal: ${error ?? 'tidak diketahui'}');
    }
    proxies[i] = ProxyEntry(
      id: old.id,
      name: old.name,
      scheme: old.scheme,
      host: old.host,
      port: old.port,
      enabled: old.enabled,
      hasAuth: old.hasAuth,
      tcpMs: tcpMs,
      traceMs: traceMs,
      healthy: ok,
      checkedAt: DateTime.now(),
      exitIp: ip,
      exitCountry: country,
      lastError: ok ? null : error,
      failStreak: streak,
      locName: old.locName,
      lat: old.lat,
      lng: old.lng,
    );
    await _persistProxies();
    final diedNow = !old.dead && proxies[i].dead;
    if (diedNow) {
      AppLog.add(AppLogLevel.error, 'proxy',
          '${old.label} ditandai mati setelah $streak kegagalan berturut-turut.',
          hint: 'Tes ulang proxy, perbaiki alamatnya, atau nonaktifkan di Manajer Proxy.');
    }
    return diedNow;
  }

  /// Tes otomatis proxy setiap N menit (0 = mati). Berjalan saat layar Daftar proxy terbuka.
  int proxyAutoTestMinutes = 0;

  Future<void> setProxyAutoTestMinutes(int m) async {
    proxyAutoTestMinutes = m;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(PrefsKeys.proxyAutoTest, m);
  }

  Future<Map<String, ProxyCredentials>> proxyCredentialsMap() async {
    final m = <String, ProxyCredentials>{};
    for (final e in proxies.where((e) => e.hasAuth)) {
      final c = await proxyStore.credentials(e.id);
      if (c != null) m[e.id] = c;
    }
    return m;
  }

  // ---- Skenario ----
  Future<void> _persistScenarios() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        PrefsKeys.scenarios, ScenarioPreset.encodeList(scenarios));
    notifyListeners();
  }

  Future<void> saveScenario(ScenarioPreset p) async {
    final i = scenarios.indexWhere((e) => e.id == p.id);
    if (i >= 0) {
      scenarios[i] = p;
    } else {
      scenarios.add(p);
    }
    await _persistScenarios();
    if (activeScenarioId == p.id) await applyScenario(p);
  }

  Future<void> removeScenario(String id) async {
    scenarios.removeWhere((e) => e.id == id);
    if (activeScenarioId == id) await clearScenario();
    await _persistScenarios();
  }

  Future<void> clearScenario() async {
    activeScenarioId = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(PrefsKeys.activeScenario);
    notifyListeners();
  }

  /// Satu ketukan: lokasi aktif, zona waktu, bahasa (mengikuti lokasi), proxy,
  /// dan akurasi diterapkan sekaligus ke profil aktif. Mock GPS yang sedang
  /// berjalan dipindahkan ke titik baru.
  Future<void> applyScenario(ScenarioPreset p) async {
    await setActiveLocation(p.location, keepScenario: true);
    final base = activeProfile;
    if (base != null) {
      await saveProfile(base.copyWith(
        timezone: p.timezone,
        language: p.language,
        proxyId: p.proxyId,
        proxy: '',
      ));
    }
    activeScenarioId = p.id;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefsKeys.activeScenario, p.id);
    notifyListeners();
    try {
      final st = await NativeBridge.mockLocationStatus();
      if (st['active'] == true) {
        await NativeBridge.startMockLocation(p.lat, p.lng,
            accuracy: p.accuracy);
      }
    } catch (_) {}
  }

  // ---- Sesi web yang sedang berlaku (untuk Skor kebocoran & rute kecil) ----

  /// Profil + lokasi yang akan dipakai WRT Web sekarang; sama dengan aturan
  /// di WebViewScreen (Setting profil, lalu skenario menang untuk lokasi).
  ({IdentityProfile profile, ActiveLocation? location}) effectiveWebSession() {
    final base = activeProfile ?? const IdentityProfile(id: 'default');
    final profile = deviceProfile.applyTo(base).sanitized();
    var loc = deviceProfile.webLocation ?? activeLocation;
    final sc = activeScenario;
    if (sc != null) loc = activeLocation ?? sc.location;
    return (profile: profile, location: loc);
  }

  /// Rute AI: selalu ikut proxy profil, tidak terpengaruh pilihan rute kecil.
  Future<RouteTarget> resolveAiRoute() async {
    final profile = activeProfile;
    final plan = profile == null
        ? ProxyPlan.none
        : buildProxyPlan(
            profile: profile,
            entries: proxies,
            credentials: await proxyCredentialsMap(),
            failover: proxyFailover,
          );
    return planRoute(mode: RouteMode.proxy, plan: plan);
  }

  // ---- Rute koneksi kecil ----
  Future<RouteTarget> resolveSmallRoute() async {
    final profile = activeProfile;
    final plan = profile == null
        ? ProxyPlan.none
        : buildProxyPlan(
            profile: profile,
            entries: proxies,
            credentials: await proxyCredentialsMap(),
            failover: proxyFailover,
          );
    return planRoute(mode: smallRoute, plan: plan);
  }

  /// Pengambil teks untuk pencarian tempat yang mengikuti rute kecil.
  TextFetcher get routedFetcher => routedTextFetcher(resolveSmallRoute);

  Future<void> setSmallRoute(RouteMode m) async {
    smallRoute = m;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefsKeys.smallRoute, m.name);
    notifyListeners();
  }

  Future<void> setTileCacheEnabled(bool v) async {
    tileCacheEnabled = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.tileCache, v);
    notifyListeners();
  }

  // ---- Kunci aplikasi ----
  Future<void> setAppLockEnabled(bool v) async {
    appLockEnabled = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.appLock, v);
    await NativeBridge.setSecureScreen(v);
    notifyListeners();
  }

  Future<void> setLockGraceSec(int s) async {
    if (!const [0, 30, 60, 300].contains(s)) return;
    lockGraceSec = s;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(PrefsKeys.lockGraceSec, s);
    notifyListeners();
  }

  // ---- Riwayat sesi ----
  Future<void> setSessionLogEnabled(bool v) async {
    sessionLogEnabled = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.sessionLog, v);
    notifyListeners();
  }

  Future<void> addSession(SessionRecord r) async {
    if (!sessionLogEnabled) return;
    await _sessionService.add(r);
    sessions = await _sessionService.load();
    notifyListeners();
  }

  static String? _schemeOf(String? rule) {
    final r = (rule ?? '').trim();
    if (r.isEmpty) return null;
    return r.contains('://') ? r.split('://').first : 'http';
  }

  /// Mulai mencatat sesi WRT Web. Mengembalikan id (null bila pencatatan mati).
  Future<String?> startWebSession({
    String? exitIp,
    String? country,
    ActiveLocation? location,
    String? proxyRule,
  }) async {
    if (!sessionLogEnabled) return null;
    final id = const Uuid().v4();
    await addSession(SessionRecord.safe(
      id: id,
      kind: SessionKind.web,
      startedAt: DateTime.now(),
      exitIp: exitIp,
      country: country,
      lat: location?.lat,
      lng: location?.lng,
      proxyUsed: (proxyRule ?? '').trim().isNotEmpty,
      proxyScheme: _schemeOf(proxyRule),
    ));
    return id;
  }

  Future<void> endSession(String id) async {
    await _sessionService.end(id, DateTime.now());
    sessions = await _sessionService.load();
    notifyListeners();
  }

  Future<void> startMockSession(ActiveLocation loc) async {
    AppLog.add(AppLogLevel.info, 'lokasi',
        'Lokasi tiruan aktif: ${loc.name} (±${loc.accuracy.round()} m)');
    if (_mockSessionId != null) await endSession(_mockSessionId!);
    _mockSessionId = null;
    if (!sessionLogEnabled) return;
    final id = const Uuid().v4();
    _mockSessionId = id;
    await addSession(SessionRecord.safe(
      id: id,
      kind: SessionKind.mock,
      startedAt: DateTime.now(),
      lat: loc.lat,
      lng: loc.lng,
      note: 'Akurasi ±${loc.accuracy.round()} m',
    ));
  }

  Future<void> endMockSession() async {
    final id = _mockSessionId;
    _mockSessionId = null;
    if (id != null) AppLog.add(AppLogLevel.info, 'lokasi', 'Lokasi tiruan dimatikan');
    if (id != null) await endSession(id);
  }

  /// Sesi lokasi tiruan yang dihentikan dari luar app (notifikasi / tile)
  /// tidak punya waktu selesai; tutup bila native sudah tidak aktif.
  Future<void> closeStaleMockSessions() async {
    try {
      final st = await NativeBridge.mockLocationStatus();
      if (st['active'] == true) return;
      var changed = false;
      for (final r in sessions) {
        if (r.kind == SessionKind.mock && r.endedAt == null) {
          await _sessionService.end(r.id, DateTime.now());
          changed = true;
        }
      }
      if (changed) {
        sessions = await _sessionService.load();
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> removeSession(String id) async {
    await _sessionService.remove(id);
    sessions = await _sessionService.load();
    notifyListeners();
  }

  Future<void> clearSessions() async {
    await _sessionService.clear();
    sessions = [];
    notifyListeners();
  }
}
