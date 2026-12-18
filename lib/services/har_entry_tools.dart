/// Alat murni (tanpa Flutter) untuk satu entri HAR 1.2 hasil WRT: perintah
/// cURL, ringkasan total, dan rincian terstruktur untuk layar pratinjau.
/// Dipisah dari layar supaya bisa dites tanpa UI.
library;

/// Membungkus [s] dengan tanda kutip tunggal untuk shell (POSIX).
String shellQuote(String s) {
  final escaped = s.replaceAll("'", r"'\''");
  return "'$escaped'";
}

/// Perintah `curl` untuk mengulang permintaan pada [entry]. Hanya memuat apa
/// yang ada di HAR: header kredensial tidak pernah direkam, dan nilai yang
/// disamarkan tetap berupa `[redacted]` (ganti sendiri sebelum dipakai).
String harCurl(Map<String, dynamic> entry) {
  final req = entry['request'];
  if (req is! Map) return '';
  final url = '${req['url'] ?? ''}';
  if (url.isEmpty) return '';
  final method = '${req['method'] ?? 'GET'}'.toUpperCase();
  final parts = <String>['curl', shellQuote(url)];
  if (method != 'GET') parts.addAll(['-X', method]);
  final headers = req['headers'];
  if (headers is List) {
    for (final h in headers) {
      if (h is Map && h['name'] is String && h['value'] is String) {
        parts.addAll(['-H', shellQuote('${h['name']}: ${h['value']}')]);
      }
    }
  }
  final post = req['postData'];
  if (post is Map) {
    final text = post['text'];
    final params = post['params'];
    if (text is String && text.isNotEmpty) {
      parts.addAll(['--data-raw', shellQuote(text)]);
    } else if (params is List) {
      for (final p in params) {
        if (p is Map && p['name'] != null && p.containsKey('value')) {
          parts.addAll(['--data-urlencode', shellQuote('${p['name']}=${p['value']}')]);
        }
      }
    }
  }
  return parts.join(' ');
}

/// Isi respons yang tersimpan sebagai teks, atau null bila tidak ada.
String? harResponseText(Map<String, dynamic> entry) {
  final res = entry['response'];
  if (res is! Map) return null;
  final content = res['content'];
  if (content is! Map) return null;
  final text = content['text'];
  return text is String && text.isNotEmpty ? text : null;
}

int harStatusOf(Map<String, dynamic> entry) {
  final res = entry['response'];
  final v = res is Map ? res['status'] : null;
  return v is num ? v.toInt() : 0;
}

/// Gagal = fetch/XHR/WebSocket tanpa status. Resource dari Resource Timing atau
/// onLoadResource tanpa status hanya "tidak diketahui", dan sendBeacon memang
/// tidak pernah punya status.
bool isFailedHarEntry(Map<String, dynamic> entry) =>
    harStatusOf(entry) == 0 && entry['_wrtSource'] == null && entry['_resourceType'] != 'ping';

class HarSummary {
  const HarSummary({
    required this.count,
    required this.bytes,
    required this.spanMs,
    required this.failed,
  });

  final int count;

  /// Jumlah ukuran isi respons yang diketahui (byte).
  final int bytes;

  /// Dari permintaan pertama dimulai sampai yang terakhir selesai (ms).
  final double spanMs;
  final int failed;
}

HarSummary summarizeHar(List<Map<String, dynamic>> entries) {
  var bytes = 0;
  var failed = 0;
  DateTime? first;
  DateTime? last;
  for (final e in entries) {
    final res = e['response'];
    if (res is Map) {
      final content = res['content'];
      final size = content is Map ? content['size'] : null;
      if (size is num && size > 0) bytes += size.toInt();
    }
    if (isFailedHarEntry(e)) failed++;
    final start = DateTime.tryParse('${e['startedDateTime']}');
    if (start == null) continue;
    final time = e['time'];
    final micros = time is num && time > 0 ? (time * 1000).round() : 0;
    final end = start.add(Duration(microseconds: micros));
    if (first == null || start.isBefore(first)) first = start;
    if (last == null || end.isAfter(last)) last = end;
  }
  final span = (first == null || last == null) ? 0.0 : last.difference(first).inMicroseconds / 1000.0;
  return HarSummary(count: entries.length, bytes: bytes, spanMs: span, failed: failed);
}

class HarDetailSection {
  const HarDetailSection(this.title, this.body);
  final String title;
  final String body;
}

String _headerLines(Object? headers) {
  if (headers is! List || headers.isEmpty) return '';
  return [
    for (final h in headers)
      if (h is Map) '${h['name']}: ${h['value']}',
  ].join('\n');
}

String _fmtNum(num n) => n == n.roundToDouble() ? '${n.toInt()}' : n.toStringAsFixed(1);

/// Rincian satu entri sebagai bagian-bagian teks (bagian kosong dilewati).
/// Teks isi dipotong pada [maxBody] karakter hanya untuk tampilan.
List<HarDetailSection> harDetailSections(Map<String, dynamic> entry, {int maxBody = 20000}) {
  final out = <HarDetailSection>[];
  final req = entry['request'] is Map ? entry['request'] as Map : const {};
  final res = entry['response'] is Map ? entry['response'] as Map : const {};
  final content = res['content'] is Map ? res['content'] as Map : const {};

  String clip(String s) => s.length > maxBody ? '${s.substring(0, maxBody)}\n… (dipotong untuk tampilan)' : s;

  final summary = StringBuffer('${req['method'] ?? 'GET'} ${req['url'] ?? ''}');
  final status = harStatusOf(entry);
  final statusText = '${res['statusText'] ?? ''}';
  summary.write('\nStatus: ${status == 0 ? 'tidak diketahui' : status}'
      '${statusText.isEmpty ? '' : ' $statusText'}');
  final proto = '${res['httpVersion'] ?? ''}';
  if (proto.isNotEmpty) summary.write('\nProtokol: $proto');
  final type = entry['_resourceType'];
  if (type is String && type.isNotEmpty) summary.write('\nJenis: $type');
  final source = entry['_wrtSource'];
  if (source is String && source.isNotEmpty) summary.write('\nSumber data: $source');
  if (entry['time'] is num) summary.write('\nDurasi: ${_fmtNum(entry['time'] as num)} ms');
  if (content['size'] is num) summary.write('\nUkuran isi: ${_fmtNum(content['size'] as num)} byte');
  final mime = '${content['mimeType'] ?? ''}';
  if (mime.isNotEmpty) summary.write('\nTipe isi: $mime');
  final redirect = '${res['redirectURL'] ?? ''}';
  if (redirect.isNotEmpty) summary.write('\nAlihkan ke: $redirect');
  out.add(HarDetailSection('Ringkasan', summary.toString()));

  final timings = entry['timings'];
  if (timings is Map) {
    final lines = <String>[
      for (final k in const ['blocked', 'dns', 'connect', 'ssl', 'send', 'wait', 'receive'])
        if (timings[k] is num && (timings[k] as num) >= 0) '$k: ${_fmtNum(timings[k] as num)} ms',
    ];
    if (lines.isNotEmpty) out.add(HarDetailSection('Waktu', lines.join('\n')));
  }

  final query = req['queryString'];
  if (query is List && query.isNotEmpty) {
    out.add(HarDetailSection('Parameter query', [
      for (final q in query)
        if (q is Map) '${q['name']} = ${q['value']}',
    ].join('\n')));
  }

  final reqHeaders = _headerLines(req['headers']);
  if (reqHeaders.isNotEmpty) out.add(HarDetailSection('Header permintaan', reqHeaders));

  final post = req['postData'];
  if (post is Map) {
    final b = StringBuffer();
    final text = post['text'];
    final params = post['params'];
    if (text is String && text.isNotEmpty) b.write(clip(text));
    if (params is List && params.isNotEmpty) {
      if (b.isNotEmpty) b.write('\n');
      b.write([
        for (final p in params)
          if (p is Map)
            p.containsKey('value')
                ? '${p['name']} = ${p['value']}'
                : '${p['name']} (berkas ${p['fileName'] ?? ''})',
      ].join('\n'));
    }
    final comment = '${post['comment'] ?? ''}';
    if (comment.isNotEmpty) {
      if (b.isNotEmpty) b.write('\n\n');
      b.write('Catatan: $comment');
    }
    if (b.isNotEmpty) out.add(HarDetailSection('Isi permintaan', b.toString()));
  }

  final resHeaders = _headerLines(res['headers']);
  if (resHeaders.isNotEmpty) out.add(HarDetailSection('Header respons', resHeaders));

  final body = harResponseText(entry);
  final bodyComment = '${content['comment'] ?? ''}';
  if (body != null || bodyComment.isNotEmpty) {
    final b = StringBuffer();
    if (body != null) b.write(clip(body));
    if (bodyComment.isNotEmpty) {
      if (b.isNotEmpty) b.write('\n\n');
      b.write('Catatan: $bodyComment');
    }
    out.add(HarDetailSection('Isi respons', b.toString()));
  }

  final ws = entry['_webSocketMessages'];
  if (ws is List && ws.isNotEmpty) {
    final lines = <String>[
      for (final m in ws.take(100))
        if (m is Map)
          '${m['type'] == 'send' ? '→' : '←'} ${m['_length']} byte'
              '${'${m['data'] ?? ''}'.isEmpty ? '' : '  ${m['data']}'}'
              '${m['_wrtNote'] == null ? '' : '  (${m['_wrtNote']})'}',
    ];
    out.add(HarDetailSection('Pesan WebSocket (${ws.length})', clip(lines.join('\n'))));
  }
  return out;
}
