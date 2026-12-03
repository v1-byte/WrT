import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_info.dart';
import '../models/identity_profile.dart';
import '../models/saved_location.dart';
import '../models/url_history.dart';
import '../services/app_service.dart';
import '../services/copilot_service.dart';
import '../services/history_service.dart';
import '../services/location_service.dart';
import '../services/network_diagnostics.dart';
import '../services/prefs_keys.dart';
import '../services/profile_service.dart';

class AppState extends ChangeNotifier {
  final ProfileService _profileService = ProfileService();
  final HistoryService _historyService = HistoryService();
  final LocationService _locationService = LocationService();

  List<IdentityProfile> profiles = [];
  IdentityProfile? activeProfile;
  List<UrlHistoryEntry> history = [];
  List<AppInfoModel> installedApps = [];
  List<AppInfoModel> filteredApps = [];
  Set<String> favoritePackages = {};

  /// Lokasi custom tersimpan + lokasi yang sedang dipakai sebagai "lokasi berada".
  List<SavedLocation> savedLocations = [];
  ActiveLocation? activeLocation;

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
  String openRouterKey = '';
  String openRouterModel = CopilotChat.defaultModel;
  String appSearchQuery = '';

  /// URL yang masuk lewat share / deep link.
  String? pendingSharedUrl;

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
      openRouterKey = prefs.getString(PrefsKeys.openRouterKey) ?? '';
      openRouterModel =
          prefs.getString(PrefsKeys.openRouterModel) ?? CopilotChat.defaultModel;
    } catch (e) {
      errorMessage = 'Gagal memuat data: $e';
    } finally {
      loadingProfiles = false;
      notifyListeners();
    }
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

  // ---- Lokasi custom ----
  Future<void> setActiveLocation(ActiveLocation? a) async {
    activeLocation = a;
    await _locationService.saveActive(a);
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
}
