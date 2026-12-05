import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_info.dart';
import '../models/device_profile.dart';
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
import '../services/ip_guard.dart' show isPublicIp, measureDeviceExitIp;
import '../services/location_service.dart';
import '../services/network_diagnostics.dart';
import '../services/prefs_keys.dart';
import '../services/native_bridge.dart';
import '../services/net_route.dart';
import '../services/proxy_resolver.dart';
import '../services/session_history.dart';
import '../services/profile_service.dart';
import '../services/proxy_store.dart';
import 'package:uuid/uuid.dart';

class AppState extends ChangeNotifier {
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
  Set<String> favoritePackages = {};

  /// Lokasi custom tersimpan + lokasi yang sedang dipakai sebagai "lokasi berada".
  List<SavedLocation> savedLocations = [];
  ActiveLocation? activeLocation;

  /// Setting profil (nama/IP/lokasi/email perangkat). Bila lengkap, dipakai
  /// otomatis oleh WRT Web di setiap situs.
  DeviceProfile deviceProfile = DeviceProfile.empty;

  /// Setting jaringan: mode (tanpa VPN / VPN lokal), proxy pilihan, DNS publik.
  NetworkSetup networkSetup = NetworkSetup.defaults;

  bool loadingApps = false;
  bool loadingProfiles = false;
  String? statusMessage;
  String? errorMessage;
  bool includeSystemApps = false;
  bool clearCookiesEachSession = false;
  bool desktopModeDefault = false;
  bool autoStatusOverlay = true;
  /// system | light | dark
  String themeMode = 'system';

  /// auto (penuh sekali, lalu singkat) | full | short | off
  String splashMode = 'auto';

  /// Kopilot AI (OpenRouter). Riwayat obrolan hanya di memori.
  final CopilotChat copilot = CopilotChat();

  /// Diagnosa jaringan (tab di panel Kopilot). Hasil hanya di memori.
  final NetworkDiagnostics diagnostics = NetworkDiagnostics();
  bool copilotEnabled = true;

  /// Saklar utama fitur rekam halaman (tombol rekam di WRT Web).
  bool recordEnabled = true;

  /// Penjaga IP: ukur IP keluar sebelum halaman dimuat; blokir bila proxy tidak
  /// bekerja atau IP tidak sama dengan IP kunci (Setting profil).
  bool ipGuardEnabled = true;

  /// WRT Droid: terapkan Setting profil (lokasi tiruan) sebelum membuka aplikasi.
  bool autoApplyProfile = false;
  String openRouterKey = '';
  String openRouterModel = CopilotChat.defaultModel;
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
      networkSetup =
          NetworkSetup.fromJsonString(prefs.getString(PrefsKeys.networkSetup));
      proxies = await proxyStore.load();
      proxyFailover = await proxyStore.loadFailover();
      scenarios = ScenarioPreset.decodeList(prefs.getString(PrefsKeys.scenarios));
      if (!prefs.containsKey(PrefsKeys.scenarios)) {
        scenarios = ScenarioPreset.defaults();
        await prefs.setString(PrefsKeys.scenarios, ScenarioPreset.encodeList(scenarios));
      }
      activeScenarioId = prefs.getString(PrefsKeys.activeScenario);
      favoritePackages =
          (prefs.getStringList(PrefsKeys.favoritePackages) ?? []).toSet();
      clearCookiesEachSession =
          prefs.getBool(PrefsKeys.clearCookiesEachSession) ?? false;
      desktopModeDefault =
          prefs.getBool(PrefsKeys.desktopModeDefault) ?? false;
      autoStatusOverlay =
          prefs.getBool(PrefsKeys.autoStatusOverlay) ?? true;
      themeMode = prefs.getString(PrefsKeys.themeMode) ?? 'system';
      splashMode = prefs.getString(PrefsKeys.splashMode) ?? 'auto';
      copilotEnabled = prefs.getBool(PrefsKeys.copilotEnabled) ?? true;
      recordEnabled = prefs.getBool(PrefsKeys.recordEnabled) ?? true;
      ipGuardEnabled = prefs.getBool(PrefsKeys.ipGuard) ?? true;
      autoApplyProfile = prefs.getBool(PrefsKeys.autoApplyProfile) ?? false;
      openRouterKey = prefs.getString(PrefsKeys.openRouterKey) ?? '';
      openRouterModel =
          prefs.getString(PrefsKeys.openRouterModel) ?? CopilotChat.defaultModel;
      appLockEnabled = prefs.getBool(PrefsKeys.appLock) ?? false;
      lockGraceSec = prefs.getInt(PrefsKeys.lockGraceSec) ?? 60;
      smallRoute = routeModeFrom(prefs.getString(PrefsKeys.smallRoute));
      tileCacheEnabled = prefs.getBool(PrefsKeys.tileCache) ?? true;
      sessionLogEnabled = prefs.getBool(PrefsKeys.sessionLog) ?? true;
      sessions = await _sessionService.load();
      if (appLockEnabled) await NativeBridge.setSecureScreen(true);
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
    final q = appSearchQuery.trim().toLowerCase();
    Iterable<AppInfoModel> src = installedApps;
    if (q.isNotEmpty) {
      src = src.where((a) =>
          a.name.toLowerCase().contains(q) ||
          a.packageName.toLowerCase().contains(q));
    }
    final list = src.toList();
    // Favorit di atas
    list.sort((a, b) {
      final af = favoritePackages.contains(a.packageName);
      final bf = favoritePackages.contains(b.packageName);
      if (af != bf) return af ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    filteredApps = list;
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
  String exportProfilesJson() {
    final list = profiles.map((p) => p.toJson()).toList();
    return const JsonEncoder.withIndent('  ').convert({
      'wrt_profiles_version': 1,
      'exported_at': DateTime.now().toIso8601String(),
      'profiles': list,
    });
  }

/// Import profil dari JSON (merge by id).
  Future<int> importProfilesJson(String raw) async {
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
      if (item is! Map<String, dynamic>) continue;
      final incoming = IdentityProfile.fromJson(Map<String, dynamic>.from(item)).sanitized();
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
    notifyListeners();
    return count;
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
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return history.take(8).toList();
    }
    return history
        .where((e) =>
            e.url.toLowerCase().contains(q) ||
            (e.title?.toLowerCase().contains(q) ?? false))
        .take(8)
        .toList();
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

  Future<void> setCopilotEnabled(bool v) async {
    copilotEnabled = v;
    if (!v) copilot.stop();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.copilotEnabled, v);
    notifyListeners();
  }

  Future<void> setRecordEnabled(bool v) async {
    recordEnabled = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(PrefsKeys.recordEnabled, v);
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

  Future<void> setOpenRouterConfig({required String key, required String model}) async {
    openRouterKey = key.trim();
    openRouterModel = model.trim().isEmpty ? CopilotChat.defaultModel : model.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefsKeys.openRouterKey, openRouterKey);
    await prefs.setString(PrefsKeys.openRouterModel, openRouterModel);
    notifyListeners();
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
      notes.add('Belum ada profil identitas aktif, jadi proxy belum dipasang di WRT Web.');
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
      notes.add('Aplikasi lain tetap memakai IP dan DNS jaringan biasa. Untuk DNS '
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
      tunnelCredentials = await proxyStore.credentials(entry!.id);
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
      notes.add('VPN gagal menyala: ${st['error'] ?? 'tidak ada respons dari layanan VPN'}');
      return NetworkApplyResult(ok: false, done: done, notes: notes);
    }
    if (fullTunnel) {
      done.add('Terowongan penuh tun2socks menyala melalui SOCKS5 $proxyHost:$proxyPort. '
          'Rute IPv4 dan IPv6 aplikasi diteruskan melalui proxy.');
      notes.add('Aplikasi WRT sendiri dikecualikan untuk mencegah koneksi ke proxy '
          'berputar kembali ke VPN. UDP perlu didukung server SOCKS5; bila tidak, '
          'aplikasi yang mengandalkan UDP dapat gagal tersambung. Ping/ICMP tidak '
          'diteruskan dan akses ke jaringan lokal mungkin tidak tersedia.');
    } else {
      done.add('VPN lokal menyala. DNS ${s.dnsServers.join(', ')} dipakai untuk '
          'kueri DNS IPv4 UDP/53 yang diarahkan ke DNS VPN.');
    }
    if (!fullTunnel && proxyHost.isNotEmpty) {
      if (st['proxy'] != null) {
        done.add('Proxy sistem: $proxyHost:$proxyPort.');
        notes.add('Hanya aplikasi yang mengikuti proxy sistem yang ikut berubah IP-nya '
            '(mis. Chrome). Aplikasi yang mengabaikannya tetap memakai IP biasa.');
      } else {
        notes.add('Proxy sistem butuh Android 10 ke atas, jadi hanya WRT Web yang '
            'memakai proxy.');
      }
    }
    if (!fullTunnel) {
      notes.add('Bila "Private DNS" HP diset ke nama host tertentu, pengaturan itu '
          'mengalahkan DNS di sini. Ubah ke Mati atau Otomatis.');
      notes.add('DNS lewat TCP/53 dan IPv6 belum ditangani. VPN lokal ini bukan '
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
          gps = st['active'] == true
              ? GpsOutcome.active
              : GpsOutcome.notSelected;
        }
      } on PlatformException catch (e) {
        gps = GpsOutcome.failed;
        gpsError = e.message ?? e.code;
      } catch (e) {
        gps = GpsOutcome.failed;
        gpsError = '$e';
      }
    }
    final ap = activeProfile;
    final proxyOn =
        ap != null && (ap.proxy.trim().isNotEmpty || ap.proxyId.isNotEmpty);
    // IP jaringan ponsel hanya diukur bila ada yang bisa dibandingkan (IP
    // kunci publik atau lokasi), supaya tidak ada permintaan jaringan sia-sia.
    IpResult? deviceExit;
    if (p.hasCoords || isPublicIp(p.ip)) {
      deviceExit = await measureDeviceExitIp();
    }
    return buildApplyReport(
      profile: p,
      gps: gps,
      gpsError: gpsError,
      proxyActive: proxyOn,
      deviceExit: deviceExit,
    );
  }

  // ---- Lokasi custom ----
  Future<void> setActiveLocation(ActiveLocation? a, {bool keepScenario = false}) async {
    activeLocation = a;
    await _locationService.saveActive(a);
    // Lokasi diubah manual di luar skenario: skenario tidak lagi berlaku utuh.
    final sc = activeScenario;
    if (!keepScenario && sc != null && (a == null || a.lat != sc.lat || a.lng != sc.lng)) {
      await clearScenario();
    }
    notifyListeners();
  }

  Future<SavedLocation> addSavedLocation(String name, double lat, double lng) async {
    final item = await _locationService.add(name, lat, lng);
    savedLocations = await _locationService.loadSaved();
    notifyListeners();
    return item;
  }

  Future<void> removeSavedLocation(String id) async {
    await _locationService.remove(id);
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

  /// Simpan/ubah entri. [creds] null = biarkan kredensial lama; kredensial
  /// kosong = hapus. Kata sandi hanya ke penyimpanan terenkripsi.
  Future<ProxyEntry> saveProxyEntry(ProxyEntry e, {ProxyCredentials? creds}) async {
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
    // Mengubah alamat membuat hasil tes lama tidak berlaku.
    if (i >= 0) {
      final old = proxies[i];
      final moved = old.host != entry.host || old.port != entry.port || old.scheme != entry.scheme;
      proxies[i] = moved ? entry.copyWith(clearHealth: true) : entry;
    } else {
      proxies.add(entry);
    }
    await _persistProxies();
    return entry;
  }

  Future<void> removeProxyEntry(String id) async {
    proxies.removeWhere((e) => e.id == id);
    await proxyStore.deleteCredentials(id);
    await _persistProxies();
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

  Future<void> recordProxyHealth(
    String id, {
    required bool ok,
    int? tcpMs,
    int? traceMs,
    String? ip,
    String? country,
    String? error,
  }) async {
    final i = proxies.indexWhere((e) => e.id == id);
    if (i < 0) return;
    final old = proxies[i];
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
    );
    await _persistProxies();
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
    await prefs.setString(PrefsKeys.scenarios, ScenarioPreset.encodeList(scenarios));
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
        await NativeBridge.startMockLocation(p.lat, p.lng, accuracy: p.accuracy);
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
