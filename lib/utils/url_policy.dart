/// Validasi & normalisasi URL (mirip WebUrlPolicy di proyek Kotlin).
class UrlPolicy {
  static final _blockedSchemes = {'javascript', 'data', 'file', 'about', 'blob'};

  /// Kembalikan URL aman atau null jika tidak valid.
  static String? normalize(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;

    // Tolak username:password di URL
    if (s.contains('@') && (s.startsWith('http://') || s.startsWith('https://'))) {
      try {
        final u = Uri.parse(s);
        if (u.userInfo.isNotEmpty) return null;
      } catch (_) {
        return null;
      }
    }

    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      s = 'https://$s';
    }

    final uri = Uri.tryParse(s);
    if (uri == null) return null;
    if (!uri.hasScheme || uri.host.isEmpty) return null;
    if (_blockedSchemes.contains(uri.scheme.toLowerCase())) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;

    // Host minimal
    if (uri.host.length < 2) return null;

    return uri.toString();
  }

  static bool isValidProxy(String proxy) {
    final p = proxy.trim();
    if (p.isEmpty) return true;
    // [skema://]host:port atau [ipv6]:port (skema: http, https, socks5)
    final re = RegExp(r'^((?:https?|socks5)://)?(\[[0-9a-fA-F:]+\]|[a-zA-Z0-9.-]+):(\d{1,5})$');
    final m = re.firstMatch(p);
    if (m == null) return false;
    final port = int.tryParse(m.group(3) ?? '');
    return port != null && port >= 1 && port <= 65535;
  }
}
