import '../models/identity_profile.dart';
import '../providers/app_state.dart';
import 'native_bridge.dart';

/// Build floating overlay lines + ensure overlay visible when starting a session.
class SessionStatus {
  static Future<String> buildLines({
    required String mode, // 'web' | 'droid'
    required AppState state,
    IdentityProfile? profile,
  }) async {
    final net = await NativeBridge.networkStatus();
    final mock = await NativeBridge.mockLocationStatus();
    final lines = <String>[];

    lines.add(mode == 'web' ? 'Mode: WRT Web' : 'Mode: WRT Droid');

    final label = net['label']?.toString() ?? '—';
    final online = net['online'] == true;
    final down = net['downKbps'];
    var netLine = online ? '✓ Jaringan: $label' : '○ Jaringan: $label';
    if (down is int && down > 0) {
      netLine += ' · ~${(down / 1000).toStringAsFixed(0)} Mbps↓';
    }
    lines.add(netLine);

    if (mode == 'web') {
      final p = profile ?? state.activeProfile;
      lines.add(p != null ? '✓ Profil: ${p.name}' : '○ Profil');
      lines.add(p?.effectiveUserAgent.isNotEmpty == true ? '✓ UA custom' : '○ UA bawaan');
      if (state.deviceProfile.isComplete) {
        lines.add('✓ Perangkat: ${state.deviceProfile.name}');
      }
      lines.add(p?.blockWebRtc == true ? '✓ WebRTC diblokir' : '○ WebRTC');
      lines.add(p?.proxy.isNotEmpty == true ? '✓ Proxy profil' : '○ Proxy');
      lines.add(state.clearCookiesEachSession ? '✓ Clear cookie sesi' : '○ Clear cookie');
      lines.add(state.desktopModeDefault ? '✓ Mode desktop' : '○ Mode desktop');
    } else {
      lines.add('✓ Kolom APK siap');
    }

    // Yang ditampilkan selalu identitas custom (Setting profil), bukan nilai
    // asli ponsel. Skenario aktif di Web tetap menang untuk lokasi.
    final d = state.deviceProfile;
    final loc = (mode == 'web' && state.activeScenario != null)
        ? state.activeLocation
        : (d.webLocation ?? state.activeLocation);
    lines.add(loc != null ? '✓ Lokasi custom: ${loc.name}' : '○ Lokasi custom');
    lines.add(d.isComplete ? '✓ IP custom: ${d.ip.trim()}' : '○ IP custom');
    lines.add(mock['active'] == true
        ? '● LOKASI TIRUAN AKTIF${loc != null ? ': ${loc.name}' : ''}'
        : '○ Lokasi tiruan mati');
    lines.add('✓ Overlay status');

    return lines.join('\n');
  }

  /// Show or update floating panel. Requests permission if needed.
  static Future<bool> showFloating({
    required String mode,
    required AppState state,
    IdentityProfile? profile,
  }) async {
    if (!state.autoStatusOverlay) return true;
    final can = await NativeBridge.canDrawOverlays();
    if (!can) {
      await NativeBridge.requestOverlayPermission();
      return false;
    }
    final lines = await buildLines(mode: mode, state: state, profile: profile);
    final active = await NativeBridge.overlayActive();
    if (active) {
      await NativeBridge.updateOverlay(lines: lines);
    } else {
      await NativeBridge.startOverlay(lines: lines);
    }
    return true;
  }
}
