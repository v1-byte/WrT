import 'dart:convert';

/// Edit halaman di WRT Web (fitur "Edit halaman").
///
/// Batasan yang ditegakkan di sini, bukan hanya di prompt AI:
///  - hanya situs yang ada di daftar "situs milik saya" (tanpa daftar = tidak ada yang boleh);
///  - hanya perubahan DOM dan CSS di tempat: teks elemen, sembunyikan elemen, sisipkan CSS;
///  - tidak ada eval kode bebas, tidak ada akses cookie/penyimpanan, tidak ada pengiriman formulir;
///  - elemen kolom isian, formulir, skrip, tombol, dan selector yang mengarah ke kata sandi/OTP/kartu ditolak;
///  - perubahan hanya ada di halaman yang sedang terbuka dan tidak disimpan ke server situs;
///  - setiap perubahan dicatat di `window.__wrtEdits` dan bisa dibatalkan lewat [buildUndoJs].
enum PageEditKind { setText, hide, addCss }

class PageEdit {
  const PageEdit(this.kind, {this.selector = '', this.value = ''});
  final PageEditKind kind;
  final String selector;
  final String value;

  String describe() {
    switch (kind) {
      case PageEditKind.setText:
        return 'Ubah teks “$selector” menjadi “${value.length > 60 ? '${value.substring(0, 60)}…' : value}”';
      case PageEditKind.hide:
        return 'Sembunyikan “$selector”';
      case PageEditKind.addCss:
        return 'Tambah gaya CSS (${value.length} karakter)';
    }
  }
}

/// Pratinjau satu perubahan: berapa elemen yang cocok dan potongan teks awalnya.
/// Hanya dibaca dari halaman; halaman tidak diubah sampai pengguna menekan Terapkan.
class EditPreview {
  const EditPreview(this.count, this.before);
  final int count;
  final List<String> before;
  static const none = EditPreview(0, []);
}

class PageEditPlan {
  const PageEditPlan(this.edits, this.rejected);
  final List<PageEdit> edits;
  final List<String> rejected;
  bool get isEmpty => edits.isEmpty;
}

class PageEditor {
  PageEditor._();

  static const int maxEdits = 20;
  static const int maxValueChars = 2000;
  static const int maxSelectorChars = 200;
  static const int maxMatchesPerEdit = 50;

  /// Penjaga di sisi halaman: selector yang lolos (mis. `body`, `#app`) tetap
  /// tidak boleh mengubah teks wadah yang memuat kolom isian atau formulir.
  /// Semua operasi menolak elemen struktural atau elemen yang berisi kontrol sensitif.
  static const String _guardJs =
      'function ok(e,strict){var t=(e.tagName||"").toLowerCase();'
      'if(!t||t==="html"||t==="body"||t==="head"||(e.id||"").toLowerCase()==="app")return false;'
      'if(e.isContentEditable||e.matches("input,textarea,select,option,form,button,iframe,script,object,embed,[contenteditable]"))return false;'
      'if(e.closest("form")||e.querySelector("input,textarea,select,option,form,button,iframe,script,object,embed,[contenteditable]"))return false;'
      'return true;}';

  /// Token yang tidak boleh muncul di selector. Dicocokkan per kata utuh
  /// (dipecah di non-alfanumerik dan batas camelCase), jadi "shopping" tidak
  /// terkena "pin" dan "author" tidak terkena "auth".
  static const Set<String> _blockedSelectorTokens = {
    'input', 'textarea', 'select', 'option', 'form', 'button', 'script',
    'iframe', 'object', 'embed', 'password', 'passwd', 'passcode', 'otp',
    'pin', 'card', 'cvv', 'cvc', 'iban', 'token', 'csrf', 'auth', 'login',
    'signin', 'secret', 'ssn', 'cc',
  };
  // Awalan kata yang juga ditolak (authentication, authorization, ...).
  static const List<String> _blockedSelectorPrefixes = ['authent', 'authori'];

  static List<String> _selectorTokens(String sel) {
    final spaced = sel.replaceAllMapped(
        RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]}');
    return spaced
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.isNotEmpty)
        .toList();
  }

  static const List<String> _blockedCssWords = [
    'url(', 'image-set(', 'src(', 'image(', 'element(', 'paint(', 'cross-fade(',
    '@import', '@namespace', '@font-face', 'expression(', '<', '>',
    'javascript:', 'behavior:', '-moz-binding',
  ];

  /// Normalisasi CSS sebelum dicek: buang komentar, urai escape (`u\72l(` ->
  /// `url(`), huruf kecil, dan buang spasi.
  static String normalizeCss(String css) =>
      _unescapeCss(css).toLowerCase().replaceAll(RegExp(r'\s+'), '');

  static String _unescapeCss(String css) {
    final t = css.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
    return t.replaceAllMapped(
        RegExp(r'\\([0-9a-fA-F]{1,6})[ \t\r\n\f]?|\\([^\n])'), (m) {
      final hex = m[1];
      if (hex != null) {
        final cp = int.parse(hex, radix: 16);
        if (cp == 0 || cp > 0x10FFFF) return '';
        return String.fromCharCode(cp);
      }
      return m[2]!;
    });
  }

  /// Apakah [url] berada di salah satu domain milik pengguna.
  /// Entri "*.contoh.com" dan "contoh.com" sama-sama mencakup subdomain.
  static bool originAllowed(String url, List<String> owned) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return false;
    if (uri.scheme != 'https' && uri.scheme != 'http') return false;
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return false;
    for (final raw in owned) {
      final d = raw.trim().toLowerCase().replaceFirst(RegExp(r'^\*\.'), '');
      if (d.isEmpty) continue;
      if (host == d || host.endsWith('.$d')) return true;
    }
    return false;
  }

  static String? checkSelector(String s) {
    final sel = s.trim();
    if (sel.isEmpty) return 'selector kosong';
    if (sel.length > maxSelectorChars) return 'selector terlalu panjang';
    if (RegExp(r'[<>{};]').hasMatch(sel)) return 'selector berisi karakter terlarang';
    // Escape CSS di selector (`\69nput`) diurai dulu agar tidak lolos.
    final plain = _unescapeCss(sel);
    if (RegExp(r'(^|[\s>+~,(])(?:html|body)(?=$|[\s>+~.#:[\]])', caseSensitive: false)
            .hasMatch(plain) ||
        RegExp(r'(^|[\s>+~,(])#app(?=$|[\s>+~.#:[\]])', caseSensitive: false)
            .hasMatch(plain)) {
      return 'selector menyentuh wadah halaman terlarang';
    }
    for (final t in _selectorTokens(plain)) {
      if (_blockedSelectorTokens.contains(t) ||
          _blockedSelectorPrefixes.any(t.startsWith)) {
        return 'selector menyentuh elemen terlarang ($t)';
      }
    }
    return null;
  }

  static String? checkCss(String css) {
    if (css.trim().isEmpty) return 'CSS kosong';
    if (css.length > maxValueChars) return 'CSS terlalu panjang';
    final low = normalizeCss(css);
    for (final bad in _blockedCssWords) {
      if (low.contains(bad)) return 'CSS berisi "$bad"';
    }
    return null;
  }

  /// Membaca balasan AI dengan format:
  /// {"edits":[{"op":"set_text","selector":"h1","value":"..."},
  ///            {"op":"hide","selector":".iklan"},
  ///            {"op":"add_css","value":"h1{color:#c0c0c0}"}]}
  /// Bila situs [pageUrl] tidak termasuk [owned], tidak ada perubahan yang dihasilkan.
  static PageEditPlan parse(
    String raw, {
    required String pageUrl,
    required List<String> owned,
  }) {
    if (!originAllowed(pageUrl, owned)) {
      return const PageEditPlan(
        [],
        ['Situs ini belum ada di daftar situs milik kamu, jadi tidak bisa diedit.'],
      );
    }
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) {
      return const PageEditPlan([], ['Balasan AI bukan JSON.']);
    }
    Object? decoded;
    try {
      decoded = jsonDecode(raw.substring(start, end + 1));
    } catch (_) {
      return const PageEditPlan([], ['JSON dari AI tidak valid.']);
    }
    if (decoded is! Map || decoded['edits'] is! List) {
      return const PageEditPlan([], ['Format harus {"edits":[...]}.']);
    }

    final edits = <PageEdit>[];
    final rejected = <String>[];
    for (final item in (decoded['edits'] as List)) {
      if (edits.length >= maxEdits) {
        rejected.add('Lebih dari $maxEdits perubahan; sisanya diabaikan.');
        break;
      }
      if (item is! Map) {
        rejected.add('Item perubahan bukan objek.');
        continue;
      }
      final op = item['op']?.toString() ?? '';
      final sel = item['selector']?.toString() ?? '';
      final val = item['value']?.toString() ?? '';

      if (op == 'set_text') {
        final err = checkSelector(sel) ??
            (val.length > maxValueChars ? 'teks terlalu panjang' : null);
        if (err != null) {
          rejected.add('set_text “$sel”: $err');
        } else {
          edits.add(PageEdit(PageEditKind.setText, selector: sel.trim(), value: val));
        }
      } else if (op == 'hide') {
        final err = checkSelector(sel);
        if (err != null) {
          rejected.add('hide “$sel”: $err');
        } else {
          edits.add(PageEdit(PageEditKind.hide, selector: sel.trim()));
        }
      } else if (op == 'add_css') {
        final err = checkCss(val);
        if (err != null) {
          rejected.add('add_css: $err');
        } else {
          edits.add(PageEdit(PageEditKind.addCss, value: val));
        }
      } else {
        rejected.add('Operasi “$op” tidak dikenal.');
      }
    }
    return PageEditPlan(edits, rejected);
  }

  /// JS untuk menerapkan [plan] di halaman WebView. Semua nilai masuk sebagai
  /// string JSON, bukan disisipkan mentah, sehingga tidak bisa keluar dari literal.
  static String buildApplyJs(PageEditPlan plan) {
    final b = StringBuffer(
      '(function(){var log=window.__wrtEdits=window.__wrtEdits||[];var n=0;$_guardJs',
    );
    for (final e in plan.edits) {
      final sel = jsonEncode(e.selector);
      final cap = maxMatchesPerEdit;
      if (e.kind == PageEditKind.setText) {
        b.write(
          'try{var els=document.querySelectorAll($sel);'
          'for(var i=0;i<els.length&&i<$cap;i++){'
          'if(!ok(els[i],true))continue;'
          'log.push({t:"text",el:els[i],old:els[i].innerHTML});'
          'els[i].textContent=${jsonEncode(e.value)};n++;}}catch(_){}',
        );
      } else if (e.kind == PageEditKind.hide) {
        b.write(
          'try{var hs=document.querySelectorAll($sel);'
          'for(var j=0;j<hs.length&&j<$cap;j++){'
          'if(!ok(hs[j],false))continue;'
          'log.push({t:"hide",el:hs[j],old:hs[j].style.getPropertyValue("display"),'
          'pr:hs[j].style.getPropertyPriority("display")});'
          'hs[j].style.setProperty("display","none","important");n++;}}catch(_){}',
        );
      } else {
        b.write(
          'try{var st=document.createElement("style");'
          'st.setAttribute("data-wrt-edit","1");'
          'st.textContent=${jsonEncode(e.value)};'
          'document.head.appendChild(st);'
          'log.push({t:"style",el:st});n++;}catch(_){}',
        );
      }
    }
    b.write('return n;})();');
    return b.toString();
  }

  /// JS read-only: untuk tiap perubahan, jumlah elemen yang cocok dan teks awalnya.
  /// Hasilnya JSON array dengan urutan sama dengan plan.edits.
  static String buildPreviewJs(PageEditPlan plan) {
    final b = StringBuffer('(function(){var out=[];$_guardJs');
    for (final e in plan.edits) {
      if (e.kind == PageEditKind.addCss) {
        b.write('out.push({c:0,b:[]});');
        continue;
      }
      final sel = jsonEncode(e.selector);
      final cap = maxMatchesPerEdit;
      b.write(
        'try{var ps=document.querySelectorAll($sel),pb=[],cnt=0;'
        'for(var i=0;i<ps.length&&i<$cap;i++){'
        'if(!ok(ps[i],${e.kind == PageEditKind.setText}))continue;cnt++;'
        'pb.push(String(ps[i].textContent||"").replace(/\\s+/g," ").trim().slice(0,120));}'
        'out.push({c:cnt,b:pb.slice(0,5)});}catch(_){out.push({c:0,b:[]});}',
      );
    }
    b.write('return JSON.stringify(out);})();');
    return b.toString();
  }

  /// Membaca hasil [buildPreviewJs]. Data rusak menghasilkan pratinjau kosong, bukan galat.
  static List<EditPreview> parsePreview(String json, int expected) {
    try {
      final j = jsonDecode(json);
      if (j is! List) return List.filled(expected, EditPreview.none);
      return [
        for (var i = 0; i < expected; i++)
          if (i < j.length && j[i] is Map)
            EditPreview(
              (j[i]['c'] as num?)?.toInt() ?? 0,
              [
                for (final t in (j[i]['b'] as List? ?? const [])) t.toString(),
              ],
            )
          else
            EditPreview.none,
      ];
    } catch (_) {
      return List.filled(expected, EditPreview.none);
    }
  }

  /// JS untuk membatalkan semua perubahan yang tercatat di halaman ini, urut terbalik.
  static String buildUndoJs() {
    return '(function(){var log=window.__wrtEdits||[];var n=0;'
        'for(var i=log.length-1;i>=0;i--){var r=log[i];try{'
        'if(r.t==="text"){r.el.innerHTML=r.old;}'
        'else if(r.t==="hide"){if(r.old){r.el.style.setProperty("display",r.old,r.pr||"");}'
        'else{r.el.style.removeProperty("display");}}'
        'else if(r.t==="style"){r.el.remove();}'
        'n++;}catch(_){}}'
        'window.__wrtEdits=[];return n;})();';
  }
}
