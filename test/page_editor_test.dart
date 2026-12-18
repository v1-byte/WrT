import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/page_editor.dart';

const _owned = ['contohku.com'];
const _url = 'https://www.contohku.com/produk';

void main() {
  stage2Tests();
  group('originAllowed', () {
    test('domain milik pengguna dan subdomainnya diterima', () {
      expect(PageEditor.originAllowed(_url, _owned), isTrue);
      expect(PageEditor.originAllowed('https://contohku.com/', _owned), isTrue);
    });
    test('situs lain, skema lain, dan daftar kosong ditolak', () {
      expect(PageEditor.originAllowed('https://contohku.com.evil.net/', _owned), isFalse);
      expect(PageEditor.originAllowed('https://evilcontohku.com/', _owned), isFalse);
      expect(PageEditor.originAllowed('file:///sdcard/x.html', _owned), isFalse);
      expect(PageEditor.originAllowed(_url, const []), isFalse);
    });
    test('entri wildcard *.domain dipahami', () {
      expect(PageEditor.originAllowed(_url, const ['*.contohku.com']), isTrue);
    });
  });

  group('parse', () {
    test('perubahan valid diterima', () {
      const raw = '{"edits":['
          '{"op":"set_text","selector":"h1","value":"Halo"},'
          '{"op":"hide","selector":".banner-promo"},'
          '{"op":"add_css","value":"h1{color:#c0c0c0}"}]}';
      final plan = PageEditor.parse(raw, pageUrl: _url, owned: _owned);
      expect(plan.rejected, isEmpty);
      expect(plan.edits.length, 3);
      expect(plan.edits[0].kind, PageEditKind.setText);
      expect(plan.edits[1].kind, PageEditKind.hide);
      expect(plan.edits[2].kind, PageEditKind.addCss);
    });

    test('situs tidak dimiliki: nol perubahan', () {
      const raw = '{"edits":[{"op":"hide","selector":".x"}]}';
      final plan = PageEditor.parse(raw, pageUrl: 'https://orang-lain.com', owned: _owned);
      expect(plan.isEmpty, isTrue);
      expect(plan.rejected, isNotEmpty);
    });

    test('selector kolom isian, formulir, dan kata sandi ditolak', () {
      const raw = '{"edits":['
          '{"op":"hide","selector":"input[type=password]"},'
          '{"op":"set_text","selector":"form .submit","value":"x"},'
          '{"op":"hide","selector":"#otp-code"},'
          '{"op":"hide","selector":"#card-number"}]}';
      final plan = PageEditor.parse(raw, pageUrl: _url, owned: _owned);
      expect(plan.isEmpty, isTrue);
      expect(plan.rejected.length, 4);
    });

    test('html, body, dan #app ditolak termasuk selector turunannya', () {
      for (final selector in ['html', 'body', '#app', '#app .content', r'#\61pp > .content']) {
        expect(PageEditor.checkSelector(selector), isNotNull, reason: selector);
      }
      final plan = PageEditor.parse(
        '{"edits":['
        '{"op":"hide","selector":"body"},'
        '{"op":"set_text","selector":"html"},'
        '{"op":"hide","selector":"#app .content"}]}',
        pageUrl: _url,
        owned: _owned,
      );
      expect(plan.edits, isEmpty);
      expect(plan.rejected.length, 3);
    });

    test('CSS berbahaya ditolak', () {
      const raw = '{"edits":['
          '{"op":"add_css","value":"body{background:url(http://x/y.png)}"},'
          '{"op":"add_css","value":"@import url(evil.css);"}]}';
      final plan = PageEditor.parse(raw, pageUrl: _url, owned: _owned);
      expect(plan.isEmpty, isTrue);
      expect(plan.rejected.length, 2);
    });

    test('operasi tak dikenal dan JSON rusak ditolak tanpa melempar error', () {
      final unknown = PageEditor.parse(
        '{"edits":[{"op":"eval","value":"alert(1)"}]}',
        pageUrl: _url,
        owned: _owned,
      );
      expect(unknown.isEmpty, isTrue);
      final broken = PageEditor.parse('{ini bukan json}', pageUrl: _url, owned: _owned);
      expect(broken.isEmpty, isTrue);
      final prose = PageEditor.parse('Maaf, saya tidak bisa.', pageUrl: _url, owned: _owned);
      expect(prose.isEmpty, isTrue);
    });

    test('batas jumlah perubahan dipatuhi', () {
      final items = List.generate(
        30,
        (i) => '{"op":"hide","selector":".item$i"}',
      ).join(',');
      final plan = PageEditor.parse('{"edits":[$items]}', pageUrl: _url, owned: _owned);
      expect(plan.edits.length, PageEditor.maxEdits);
      expect(plan.rejected.any((r) => r.contains('sisanya')), isTrue);
    });
  });

  group('buildApplyJs / buildUndoJs', () {
    test('nilai dan selector di-escape sebagai string JSON', () {
      const raw = '{"edits":[{"op":"set_text","selector":"h1","value":"Dia bilang \\"halo\\"</script>"}]}';
      final plan = PageEditor.parse(raw, pageUrl: _url, owned: _owned);
      final js = PageEditor.buildApplyJs(plan);
      expect(js, contains('"Dia bilang \\"halo\\"</script>"'));
      expect(js, contains('"h1"'));
      expect(js, startsWith('(function(){'));
      expect(js, endsWith('})();'));
    });

    test('perubahan tercatat untuk undo', () {
      const raw = '{"edits":[{"op":"hide","selector":".promo"}]}';
      final plan = PageEditor.parse(raw, pageUrl: _url, owned: _owned);
      final apply = PageEditor.buildApplyJs(plan);
      expect(apply, contains('t:"hide"'));
      final undo = PageEditor.buildUndoJs();
      expect(undo, contains('removeProperty("display")'));
      expect(undo, contains('window.__wrtEdits=[]'));
    });

    test('rencana kosong tetap menghasilkan JS yang valid bentuknya', () {
      const plan = PageEditPlan([], []);
      expect(PageEditor.buildApplyJs(plan), contains('return n;'));
    });
  });
}

void stage2Tests() {
  group('tahap 2: selector dan CSS', () {
    test('filter kata utuh: shopping dan author lolos, pin dan auth ditolak', () {
      expect(PageEditor.checkSelector('.shopping-cart-banner'), isNull);
      expect(PageEditor.checkSelector('.author-name'), isNull);
      expect(PageEditor.checkSelector('.pin-code'), isNotNull);
      expect(PageEditor.checkSelector('#auth-box'), isNotNull);
      expect(PageEditor.checkSelector('#cardNumber'), isNotNull);
      expect(PageEditor.checkSelector('.authentication'), isNotNull);
      expect(PageEditor.checkSelector(r'\69nput'), isNotNull);
    });

    test('CSS: escape, komentar, dan image-set tidak lolos', () {
      expect(PageEditor.checkCss(r'a{background:u\72l(http://x/y)}'), isNotNull);
      expect(PageEditor.checkCss(r'a{background:\75 rl(http://x/y)}'), isNotNull);
      expect(PageEditor.checkCss('a{background:ur/**/l(x)}'), isNotNull); // konservatif
      expect(PageEditor.checkCss('a{background:image-set("x.png" 1x)}'), isNotNull);
      expect(PageEditor.checkCss('h1{color:#c0c0c0}'), isNull);
    });

    test('JS: guard, undo innerHTML, dan hide menyimpan nilai lama', () {
      final plan = PageEditor.parse(
        '{"edits":[{"op":"set_text","selector":"p","value":"x"},{"op":"hide","selector":".a"}]}',
        pageUrl: _url,
        owned: _owned,
      );
      final js = PageEditor.buildApplyJs(plan);
      expect(js, contains('function ok('));
      expect(js, contains('old:els[i].innerHTML'));
      expect(js, contains('(e.id||"").toLowerCase()==="app"'));
      expect(js, contains('e.querySelector("input,textarea,select,option,form,button'));
      final undo = PageEditor.buildUndoJs();
      expect(undo, contains('r.el.innerHTML=r.old'));
    });
  });
}
