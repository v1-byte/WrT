import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/tab_transition.dart';

class _Counter extends StatefulWidget {
  final String label;
  const _Counter(this.label);
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int n = 0;
  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: () => setState(() => n++),
        child: Text('${widget.label}:$n'),
      );
}

Widget _wrap(int index, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(
          body: SizedBox(
            width: 300,
            height: 400,
            child: AnimatedIndexedStack(
              index: index,
              children: const [_Counter('A'), _Counter('B')],
            ),
          ),
        ),
      ),
    );

void main() {
  test('glassSigma: puncak di tengah, selalu > 0', () {
    expect(glassSigma(0, 4), greaterThan(0));
    expect(glassSigma(1, 4), greaterThan(0));
    expect(glassSigma(0.5, 4), closeTo(4, 1e-9));
    expect(glassSigma(0.25, 4), lessThan(glassSigma(0.5, 4)));
  });

  testWidgets('awalnya hanya halaman aktif yang terlihat', (t) async {
    await t.pumpWidget(_wrap(0));
    expect(find.text('A:0'), findsOneWidget);
    expect(find.text('B:0', skipOffstage: true), findsNothing);
    expect(find.text('B:0', skipOffstage: false), findsOneWidget);
  });

  testWidgets('pindah halaman: keduanya tampak sebentar lalu hanya yang baru',
      (t) async {
    await t.pumpWidget(_wrap(0));
    await t.pumpWidget(_wrap(1));
    await t.pump(const Duration(milliseconds: 120));
    expect(find.text('A:0'), findsOneWidget); // lama masih keluar
    expect(find.text('B:0'), findsOneWidget); // baru sedang masuk
    await t.pumpAndSettle();
    expect(find.text('A:0'), findsNothing);
    expect(find.text('B:0'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('state halaman tetap hidup setelah pindah bolak-balik',
      (t) async {
    await t.pumpWidget(_wrap(0));
    await t.tap(find.text('A:0'));
    await t.pump();
    expect(find.text('A:1'), findsOneWidget);
    await t.pumpWidget(_wrap(1));
    await t.pumpAndSettle();
    await t.pumpWidget(_wrap(0));
    await t.pumpAndSettle();
    expect(find.text('A:1'), findsOneWidget);
  });

  testWidgets('halaman yang tidak aktif tidak menerima sentuhan', (t) async {
    await t.pumpWidget(_wrap(1));
    await t.pumpAndSettle();
    await t.tap(find.text('B:0'));
    await t.pump();
    expect(find.text('B:1'), findsOneWidget);
  });

  testWidgets('animasi dimatikan: pindah langsung tanpa halaman lama',
      (t) async {
    await t.pumpWidget(_wrap(0, reduce: true));
    await t.pumpWidget(_wrap(1, reduce: true));
    await t.pump();
    expect(find.text('A:0'), findsNothing);
    expect(find.text('B:0'), findsOneWidget);
  });
}
