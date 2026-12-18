import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/page_editor.dart';

void main() {
  const plan = PageEditPlan([
    PageEdit(PageEditKind.setText, selector: 'h1', value: 'Baru'),
    PageEdit(PageEditKind.hide, selector: '.iklan'),
    PageEdit(PageEditKind.addCss, value: 'h1{color:red}'),
  ], []);

  test('JS pratinjau hanya membaca, tidak mengubah elemen', () {
    final js = PageEditor.buildPreviewJs(plan);
    expect(js, contains('querySelectorAll("h1")'));
    expect(js, contains('querySelectorAll(".iklan")'));
    expect(js, isNot(contains('textContent=')));
    expect(js, isNot(contains('style.setProperty')));
    expect(js, isNot(contains('appendChild')));
    expect(js, contains('JSON.stringify(out)'));
  });

  test('pengurai pratinjau mengisi jumlah dan teks awal', () {
    final out = PageEditor.parsePreview(
        '[{"c":2,"b":["Judul lama","Judul kedua"]},{"c":1,"b":[]},{"c":0,"b":[]}]', 3);
    expect(out[0].count, 2);
    expect(out[0].before, ['Judul lama', 'Judul kedua']);
    expect(out[1].count, 1);
    expect(out[2].count, 0);
  });

  test('data rusak menghasilkan pratinjau kosong, bukan galat', () {
    final out = PageEditor.parsePreview('bukan json', 2);
    expect(out.length, 2);
    expect(out.every((e) => e.count == 0), isTrue);
    final short = PageEditor.parsePreview('[{"c":1,"b":["a"]}]', 3);
    expect(short[0].count, 1);
    expect(short[2].count, 0);
  });
}
