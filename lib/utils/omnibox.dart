import '../models/url_history.dart';
import 'url_policy.dart';

/// Mesin pencari untuk kolom WRT Web. Pencarian hanya dibuka sebagai halaman biasa di WebView WRT
/// (profil, proxy, dan Penjaga IP yang sama); tidak ada permintaan jaringan dari sisi Dart.
enum SearchEngine {
  duckduckgo('DuckDuckGo', 'duckduckgo.com', '/'),
  google('Google', 'www.google.com', '/search'),
  bing('Bing', 'www.bing.com', '/search'),
  brave('Brave', 'search.brave.com', '/search');

  final String label;
  final String host;
  final String path;
  const SearchEngine(this.label, this.host, this.path);

  static SearchEngine fromKey(String? k) =>
      SearchEngine.values.firstWhere((e) => e.name == k, orElse: () => SearchEngine.duckduckgo);
}

/// Hasil menerjemahkan isian kolom: [url] sudah lolos [UrlPolicy.normalize].
class OmniTarget {
  final String url;
  final bool isSearch;

  /// Teks yang tampil di baris pertama daftar saran: host untuk alamat, kata kunci untuk pencarian.
  final String display;
  const OmniTarget(this.url, this.isSearch, this.display);
}

/// Logika murni kolom alamat/pencari. Tanpa jaringan, tanpa platform, supaya mudah diuji.
class Omnibox {
  static const _blockedPrefixes = ['javascript:', 'data:', 'file:', 'about:', 'blob:', 'vbscript:'];

  /// Ekstensi berkas yang sering salah dikira domain ("laporan.pdf"): diperlakukan sebagai pencarian.
  static const _fileExt = {
    'txt', 'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'png', 'jpg', 'jpeg', 'gif', 'webp',
    'zip', 'rar', 'apk', 'exe', 'mp3', 'mp4', 'json', 'xml', 'csv', 'log', 'dart', 'kt',
  };

  static final _hostLike = RegExp(
    r'^(localhost|(\d{1,3}\.){3}\d{1,3}|([a-z0-9][a-z0-9-]*\.)+[a-z]{2,})(:\d{1,5})?([/?#].*)?$',
    caseSensitive: false,
  );

  static final _tracking = RegExp(
    r'^(utm_[a-z_]+|fbclid|gclid|dclid|msclkid|yclid|igshid|mc_eid|mc_cid|_ga|_gl)$',
    caseSensitive: false,
  );

  /// Apakah [s] tampak seperti alamat (bukan kata pencarian).
  static bool looksLikeUrl(String s) {
    final t = s.trim();
    if (t.isEmpty || RegExp(r'\s').hasMatch(t)) return false;
    final lower = t.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) return true;
    if (!_hostLike.hasMatch(t)) return false;
    final host = t.split(RegExp(r'[/?#:]')).first.toLowerCase();
    final tld = host.contains('.') ? host.split('.').last : '';
    return !_fileExt.contains(tld);
  }

  /// Ambil alamat dari teks yang ditempel (mis. dari tombol Bagikan: "Lihat ini https://… ").
  static String? extractUrl(String text) {
    final m = RegExp(r'''https?://[^\s<>"']+''', caseSensitive: false).firstMatch(text);
    if (m == null) return null;
    var u = m.group(0)!;
    while (u.isNotEmpty && '.,;:!?)]}'.contains(u[u.length - 1])) {
      u = u.substring(0, u.length - 1);
    }
    return u.isEmpty ? null : u;
  }

  /// Buang parameter pelacak (utm_*, fbclid, gclid, ...) dan sisakan parameter lain apa adanya.
  static String stripTracking(String url) {
    final hash = url.indexOf('#');
    final frag = hash < 0 ? '' : url.substring(hash);
    final rest = hash < 0 ? url : url.substring(0, hash);
    final q = rest.indexOf('?');
    if (q < 0) return url;
    final base = rest.substring(0, q);
    final kept = rest
        .substring(q + 1)
        .split('&')
        .where((p) => p.isNotEmpty && !_tracking.hasMatch(p.split('=').first))
        .toList();
    return base + (kept.isEmpty ? '' : '?${kept.join('&')}') + frag;
  }

  /// Bersihkan isian hasil tempel: ambil alamat dari teks sekitarnya, buang pelacak. Bila tidak ada
  /// alamat di dalamnya, teksnya dikembalikan apa adanya (bisa kata pencarian).
  static String cleanPasted(String raw) {
    final t = raw.trim();
    final u = extractUrl(t);
    return u == null ? t : stripTracking(u);
  }

  /// Parameter wilayah/bahasa mengikuti bahasa PROFIL (mis. "id-ID"), bukan bahasa HP asli.
  static Map<String, String> _regionParams(SearchEngine e, String language) {
    final m = RegExp(r'^([A-Za-z]{2,3})(?:-([A-Za-z]{2}))?').firstMatch(language.trim());
    if (m == null) return const {};
    final lang = m.group(1)!.toLowerCase();
    final region = m.group(2)?.toUpperCase();
    switch (e) {
      case SearchEngine.google:
        return {'hl': lang, if (region != null) 'gl': region};
      case SearchEngine.duckduckgo:
        return region == null ? const {} : {'kl': '${region.toLowerCase()}-$lang'};
      case SearchEngine.bing:
        return {'setlang': region == null ? lang : '$lang-$region'};
      case SearchEngine.brave:
        return const {};
    }
  }

  /// Ubah isian jadi alamat aman: alamat dibuka langsung, selain itu dicari di [engine]. Hasil selalu
  /// lewat [UrlPolicy.normalize]; null berarti isian ditolak (gagal tertutup), tidak pernah "lolos diam-diam".
  static OmniTarget? resolve(
    String raw, {
    SearchEngine engine = SearchEngine.duckduckgo,
    String language = 'id-ID',
  }) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    final lower = t.toLowerCase();
    if (_blockedPrefixes.any(lower.startsWith)) return null;

    if (looksLikeUrl(t)) {
      final safe = UrlPolicy.normalize(t);
      if (safe == null) return null;
      final host = Uri.tryParse(safe)?.host ?? t;
      return OmniTarget(safe, false, host);
    }
    final uri = Uri.https(engine.host, engine.path, {'q': t, ..._regionParams(engine, language)});
    final safe = UrlPolicy.normalize(uri.toString());
    if (safe == null) return null;
    return OmniTarget(safe, true, t);
  }

  /// Saran dari riwayat: hanya profil [profileId] (entri lama tanpa profil tetap tampil), favorit
  /// dulu, lalu yang cocok di awal domain, lalu yang cocok di mana saja. Maksimal [limit].
  static List<UrlHistoryEntry> rankSuggestions(
    List<UrlHistoryEntry> history,
    String query, {
    String? profileId,
    int limit = 8,
  }) {
    final q = query.trim().toLowerCase();
    final mine = history.where((e) => e.profileId == null || e.profileId == profileId);
    if (q.isEmpty) return mine.take(limit).toList();
    int score(UrlHistoryEntry e) {
      final host = (Uri.tryParse(e.url)?.host ?? '').toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
      final url = e.url.toLowerCase();
      final title = e.title?.toLowerCase() ?? '';
      if (host.startsWith(q)) return 0;
      if (url.contains(q)) return 1;
      if (title.contains(q)) return 2;
      return -1;
    }
    final scored = <(int, int, UrlHistoryEntry)>[];
    var i = 0;
    for (final e in mine) {
      final s = score(e);
      if (s >= 0) scored.add((s + (e.isFavorite ? -10 : 0), i, e));
      i++;
    }
    scored.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    return scored.take(limit).map((x) => x.$3).toList();
  }
}
