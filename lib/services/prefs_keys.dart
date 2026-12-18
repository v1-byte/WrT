
class PrefsKeys {
  static const ipHistory = 'wrt_ip_history'; // IP perangkat yang pernah disimpan
  static const copilotEnabled = 'wrt_copilot_enabled';
  static const aiReadScreen = 'wrt_ai_read_screen';
  static const aiAgent = 'wrt_ai_agent';
  static const aiAgentAuto = 'wrt_ai_agent_auto';
  static const aiAgentSettings = 'wrt_ai_agent_settings';
  static const ownedSites = 'wrt_owned_sites'; // domain milik pengguna (boleh diedit AI)
  static const openRouterKey = 'wrt_openrouter_key';
  static const openRouterModel = 'wrt_openrouter_model';
  static const aiProvider = 'wrt_ai_provider';
  static const aiModel = 'wrt_ai_model';
  static const aiWorkerEndpoint = 'wrt_ai_worker_endpoint';
  static const splashMode = 'wrt_splash_mode';
  static const splashSeen = 'wrt_splash_seen';
  static const onboardingDone = 'wrt_onboarding_done';
  /// Persetujuan pengguna (versi 2). Naikkan angkanya bila teks persetujuan berubah agar diminta ulang.
  static const consentAccepted = 'wrt_consent_v3';
  static const consentAt = 'wrt_consent_at';
  static const favoritePackages = 'wrt_favorite_packages';
  static const appSort = 'wrt_app_sort';
  static const proxyAutoTest = 'wrt_proxy_auto_test_min'; // nama | namaTerbalik | paket | versiTerbaru
  static const clearCookiesEachSession = 'wrt_clear_cookies_session';
  static const desktopModeDefault = 'wrt_desktop_mode_default';
  static const searchEngine = 'wrt_search_engine';
  static const themeMode = 'wrt_theme_mode'; // system | light | dark
  static const themePalette = 'wrt_theme_palette';
  static const autoStatusOverlay = 'wrt_auto_status_overlay';
  static const recordEnabled = 'wrt_record_enabled';
  static const harEnabled = 'wrt_har_enabled';
  static const deviceProfile = 'wrt_device_profile';
  static const networkSetup = 'wrt_network_setup_v1';
  static const ipGuard = 'wrt_ip_guard';
  static const autoApplyProfile = 'wrt_auto_apply_profile';
  static const scenarios = 'wrt_scenarios_v1';
  static const activeScenario = 'wrt_active_scenario';
  static const smallRoute = 'wrt_small_route'; // proxy | direct
  static const tileCache = 'wrt_tile_cache';
  static const appLock = 'wrt_app_lock';
  static const lockGraceSec = 'wrt_lock_grace_sec';
  static const sessionLog = 'wrt_session_log_enabled';
  static const readinessShown = 'wrt_readiness_shown';
  static const updateRepo = 'wrt_update_repo';
  static const updateChannel = 'wrt_update_channel'; // stable | pre
  static const lastUpdateCheck = 'wrt_last_update_check_ms';
}
