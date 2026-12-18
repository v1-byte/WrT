import 'dart:math';

/// Penyamaran rahasia untuk rekaman HAR (dan tempat lain yang butuh).
///
/// Tiga lapis:
/// 1. **Nama key** ([isSecretKey]): dipecah per kata (camelCase, snake_case,
///    kebab-case), jadi `sessionId` disamarkan tetapi `sessionCount`,
///    `tokenType`, `hasPassword` tidak.
/// 2. **Bentuk nilai** ([redactValue]): JWT, `Bearer …`/`Basic …`, kunci API
///    berprefiks terkenal (sk-, ghp_, AKIA…, AIza…, xoxb-, dll.), dan string
///    acak panjang (entropi tinggi) disamarkan walau key-nya netral.
/// 3. **Path URL** ([redactPathSegments]): segmen yang tampak rahasia, segmen
///    sesudah kata pemicu (`/reset-password/<token>`, `/invite/<id>`), dan
///    parameter matriks (`;jsessionid=…`).
class SecretRedactor {
  SecretRedactor._();

  static const marker = '[redacted]';
  static const jwtMarker = '[redacted:jwt]';
  static const tokenMarker = '[redacted:token]';

  // Kata yang sendirian sudah cukup menandai rahasia.
  static const _strongWords = {
    'token', 'tokens', 'secret', 'secrets', 'password', 'passwords', 'passwd',
    'pwd', 'passphrase', 'authorization', 'cookie', 'cookies', 'credential',
    'credentials', 'apikey', 'csrf', 'xsrf', 'otp', 'bearer', 'jwt',
    'signature', 'privatekey', 'sessionid', 'sessiontoken', 'sessionkey',
    'jsessionid', 'phpsessid', 'aspsessionid', 'sessid', 'accesskey',
    'secretkey', 'clientsecret', 'refreshtoken', 'accesstoken', 'idtoken',
    'authtoken',
  };

  // Key yang rahasia hanya bila berdiri sendiri (seluruh key).
  static const _exactKeys = {
    'session', 'sid', 'sig', 'auth', 'pin', 'apisecret',
  };

  // Pasangan kata berurutan yang menandai rahasia.
  static const _pairs = {
    'api key', 'api secret', 'access key', 'secret key', 'private key',
    'client secret', 'session id', 'session key', 'session token',
    'session secret', 'session cookie', 'auth code', 'auth key', 'auth token',
    'authorization code', 'security token', 'master key', 'signing key',
  };

  // Akhiran yang membuat key jadi metadata, bukan rahasia
  // (`sessionCount`, `token_type`, `password_min_length`).
  static const _metaSuffix = {
    'count', 'counts', 'type', 'types', 'expires', 'expiry', 'exp', 'ttl',
    'len', 'length', 'size', 'url', 'uri', 'endpoint', 'enabled', 'required',
    'present', 'valid', 'exists', 'hint', 'timeout', 'total', 'limit', 'max',
    'min', 'index', 'at', 'time', 'name', 'label', 'format', 'version',
    'policy', 'rules', 'strength', 'status', 'mode', 'scheme', 'location',
    'path', 'field', 'header', 'duration', 'age', 'num', 'number',
  };

  // Awalan kalimat boolean/flag (`hasPassword`, `isSessionValid`).
  static const _flagPrefix = {
    'has', 'is', 'needs', 'need', 'require', 'requires', 'show', 'use',
    'enable', 'allow', 'should', 'can', 'did', 'was',
  };

  /// Memecah key menjadi kata huruf kecil: `X-Api-Key` → [x, api, key],
  /// `sessionCount` → [session, count], `APIKey` → [api, key].
  static List<String> words(String key) {
    final spaced = key
        .replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]}')
        .replaceAllMapped(RegExp(r'([A-Z]+)([A-Z][a-z])'), (m) => '${m[1]} ${m[2]}');
    return spaced
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.isNotEmpty)
        .toList(growable: false);
  }

  static final Map<String, bool> _keyCache = {};

  /// True bila nama key menandakan nilainya rahasia.
  static bool isSecretKey(String key) {
    if (key.isEmpty || key.length > 128) return false;
    final hit = _keyCache[key];
    if (hit != null) return hit;
    final r = _isSecretKey(key);
    if (_keyCache.length > 2048) _keyCache.clear();
    _keyCache[key] = r;
    return r;
  }

  static bool _isSecretKey(String key) {
    final w = words(key);
    if (w.isEmpty) return false;
    final joined = w.join();
    if (_exactKeys.contains(joined) || _strongWords.contains(joined)) return true;
    if (w.length > 1) {
      if (_flagPrefix.contains(w.first)) return false;
      if (_metaSuffix.contains(w.last)) return false;
    }
    for (final x in w) {
      if (_strongWords.contains(x)) return true;
    }
    for (var i = 0; i + 1 < w.length; i++) {
      if (_pairs.contains('${w[i]} ${w[i + 1]}')) return true;
    }
    // "x amz credential" dsb. sudah tertangkap kata kuat; prefiks vendor
    // tanpa pemisah (apikey, xapikey) dicek terakhir.
    return joined.endsWith('apikey') || joined.endsWith('secretkey') || joined.endsWith('accesstoken');
  }

  static final _jwt = RegExp(r'eyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}');
  // Bearer tanpa syarat; Basic/Token wajib memuat angka supaya kalimat biasa
  // ("basic understanding") tidak ikut tersamarkan.
  static final _authScheme = RegExp(
    r'\b(Bearer|bearer)\s+[A-Za-z0-9\-._~+/]{12,}=*'
    r'|\b(Basic|basic|Token|token)\s+(?=[A-Za-z\-._~+/]*[0-9])[A-Za-z0-9\-._~+/]{12,}=*',
  );
  static final _vendor = RegExp(
    r'(?<![A-Za-z0-9])('
    r'sk-(?:proj-|ant-[a-z0-9]+-)?[A-Za-z0-9_-]{20,}'
    r'|sk_(?:live|test)_[A-Za-z0-9]{16,}'
    r'|rk_(?:live|test)_[A-Za-z0-9]{16,}'
    r'|whsec_[A-Za-z0-9]{20,}'
    r'|gh[pousr]_[A-Za-z0-9]{30,}'
    r'|github_pat_[A-Za-z0-9_]{30,}'
    r'|glpat-[A-Za-z0-9_-]{20,}'
    r'|xox[abprs]-[A-Za-z0-9-]{10,}'
    r'|(?:AKIA|ASIA)[0-9A-Z]{16}'
    r'|AIza[0-9A-Za-z_-]{35}'
    r'|ya29\.[0-9A-Za-z_-]{20,}'
    r'|gsk_[A-Za-z0-9]{20,}'
    r'|hf_[A-Za-z0-9]{30,}'
    r'|npm_[A-Za-z0-9]{30,}'
    r')',
  );
  static final _opaqueChars = RegExp(r'^[A-Za-z0-9+/=_\-.~]+$');

  /// Entropi Shannon per karakter.
  static double entropy(String s) {
    if (s.isEmpty) return 0;
    final f = <int, int>{};
    for (final c in s.codeUnits) {
      f[c] = (f[c] ?? 0) + 1;
    }
    var h = 0.0;
    for (final n in f.values) {
      final p = n / s.length;
      h -= p * log(p) / ln2;
    }
    return h;
  }

  /// String acak panjang (kunci/token buram): ≥32 karakter dari alfabet
  /// token, campuran huruf besar, kecil dan angka, entropi tinggi. Hash hex
  /// dan UUID (tanpa huruf besar) sengaja tidak kena.
  static bool looksOpaqueSecret(String s) {
    if (s.length < 32 || s.length > 4096 || !_opaqueChars.hasMatch(s)) return false;
    var up = 0, low = 0, dig = 0;
    for (final c in s.codeUnits) {
      if (c >= 65 && c <= 90) {
        up++;
      } else if (c >= 97 && c <= 122) {
        low++;
      } else if (c >= 48 && c <= 57) {
        dig++;
      }
    }
    if (up < 2 || low < 2 || dig < 2) return false;
    return entropy(s) >= 4.2;
  }

  /// Menyamarkan bagian nilai yang berbentuk rahasia. Mengembalikan objek
  /// string yang sama persis bila tidak ada yang berubah.
  static String redactValue(String v) {
    if (v.length < 12) return v;
    var out = v;
    if (out.contains('eyJ')) out = out.replaceAll(_jwt, jwtMarker);
    out = out.replaceAllMapped(_authScheme, (m) => '${m[1] ?? m[2]} $marker');
    out = out.replaceAll(_vendor, tokenMarker);
    if (out != v) return out;
    // Pola dikenal dulu (supaya JWT diberi label jwt), baru string acak.
    if (looksOpaqueSecret(v)) return tokenMarker;
    return v;
  }

  /// Menyamarkan teks bebas (isi halaman, judul). Pola dikenal (JWT, Bearer,
  /// kunci vendor) dicari di seluruh teks, jadi "Bearer <token>" yang terpisah
  /// spasi tetap tertangkap. Sesudah itu tiap kata dicek sebagai string acak
  /// panjang. Spasi asli dipertahankan.
  static String redactText(String text) {
    if (text.length < 12) return text;
    final pass1 = redactValue(text);
    return pass1.splitMapJoin(
      RegExp(r'\S+'),
      onMatch: (m) => _redactWord(m[0]!),
      onNonMatch: (s) => s,
    );
  }

  static final _edgePunct = RegExp(r'^[^A-Za-z0-9]+|[^A-Za-z0-9]+$');

  static String _redactWord(String w) {
    if (w.length < 32) return w;
    final core = w.replaceAll(_edgePunct, '');
    return looksOpaqueSecret(core) ? w.replaceFirst(core, tokenMarker) : w;
  }

  // Segmen path yang membuat segmen sesudahnya dianggap tautan rahasia.
  static const _pathTriggers = {
    'reset', 'resetpassword', 'passwordreset', 'verify', 'verification',
    'confirm', 'confirmation', 'activate', 'activation', 'magic', 'magiclink',
    'invite', 'invitation', 'invites', 'unsubscribe', 'login', 'signin',
    'callback', 'share', 'shared', 'webhook', 'webhooks',
  };
  // Tanpa titik: nama berkas (app-v1.2.3.apk) bukan token.
  static final _idLike = RegExp(r'^[A-Za-z0-9_\-=+]{16,}$');

  static bool _idLikeSecret(String s) =>
      _idLike.hasMatch(s) && s.contains(RegExp(r'[0-9]')) && s.contains(RegExp(r'[A-Za-z]'));

  /// Menyamarkan segmen path. Null bila tidak ada yang berubah.
  static List<String>? redactPathSegments(List<String> segments) {
    List<String>? out;
    for (var i = 0; i < segments.length; i++) {
      final seg = segments[i];
      if (seg.isEmpty) continue;
      var next = seg;
      final semi = seg.indexOf(';');
      if (semi > 0) {
        // Parameter matriks: /cart;jsessionid=ABC
        final head = seg.substring(0, semi);
        final params = seg.substring(semi + 1).split(';').map((p) {
          final eq = p.indexOf('=');
          if (eq <= 0) return p;
          final k = p.substring(0, eq);
          final val = p.substring(eq + 1);
          if (isSecretKey(k)) return '$k=$marker';
          final r = redactValue(val);
          return identical(r, val) ? p : '$k=$r';
        });
        next = '${redactValue(head)};${params.join(';')}';
      } else {
        next = redactValue(seg);
        if (identical(next, seg) && i > 0) {
          final prev = words(segments[i - 1]).join();
          if ((_pathTriggers.contains(prev) || isSecretKey(segments[i - 1])) && _idLikeSecret(seg)) {
            next = marker;
          }
        }
      }
      if (next != seg) {
        out ??= List.of(segments);
        out[i] = next;
      }
    }
    return out;
  }

  /// Menyamarkan JSON hasil `jsonDecode`: key rahasia → [marker] (kecuali
  /// nilainya null/bool), string lain lewat [redactValue].
  static Object? redactJson(Object? value) {
    if (value is Map) {
      return value.map((k, v) {
        final key = '$k';
        if (isSecretKey(key) && v != null && v is! bool) return MapEntry(key, marker);
        return MapEntry(key, redactJson(v));
      });
    }
    if (value is List) return value.map(redactJson).toList(growable: false);
    if (value is String) return redactValue(value);
    return value;
  }
}
