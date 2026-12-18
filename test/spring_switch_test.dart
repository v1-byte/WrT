import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/spring_switch.dart';

Widget _wrap(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  testWidgets('SpringSwitch: ketuk memanggil onChanged dengan nilai terbalik',
      (t) async {
    bool? got;
    await t.pumpWidget(_wrap(
      SpringSwitch(value: false, onChanged: (v) => got = v),
    ));
    await t.tap(find.byType(SpringSwitch));
    await t.pump();
    expect(got, true);
  });

  testWidgets('SpringSwitch: nonaktif tidak merespons', (t) async {
    await t.pumpWidget(_wrap(const SpringSwitch(value: false, onChanged: null)));
    await t.tap(find.byType(SpringSwitch));
    await t.pumpAndSettle();
  });

  testWidgets('SpringSwitch: pegas berhenti (tidak berjalan terus)', (t) async {
    var v = false;
    late StateSetter set;
    await t.pumpWidget(_wrap(StatefulBuilder(builder: (c, s) {
      set = s;
      return SpringSwitch(value: v, onChanged: (x) => set(() => v = x));
    })));
    await t.tap(find.byType(SpringSwitch));
    await t.pumpAndSettle(); // menggantung bila pegas tidak pernah selesai
    expect(v, true);
  });

  testWidgets('SpringSwitch: dengan Hapus animasi langsung pindah', (t) async {
    var v = false;
    late StateSetter set;
    await t.pumpWidget(_wrap(
      StatefulBuilder(builder: (c, s) {
        set = s;
        return SpringSwitch(value: v, onChanged: (x) => set(() => v = x));
      }),
      reduce: true,
    ));
    await t.tap(find.byType(SpringSwitch));
    await t.pump();
    expect(v, true);
  });

  testWidgets('SpringSwitchListTile: ketuk baris membalik nilai', (t) async {
    bool? got;
    await t.pumpWidget(_wrap(SpringSwitchListTile(
      value: true,
      onChanged: (v) => got = v,
      title: const Text('Saklar uji'),
      subtitle: const Text('keterangan'),
    )));
    await t.tap(find.text('Saklar uji'));
    await t.pump();
    expect(got, false);
  });
}
