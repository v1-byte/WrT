import 'dart:async';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'page_recorder.dart';
import 'recording_export.dart';

class SelfTestStep {
  final String name;
  final bool ok;
  final String detail;
  const SelfTestStep(this.name, this.ok, this.detail);
}

const _testHtml = '''<!DOCTYPE html><html><head><meta charset="utf-8">
<title>WRT self-test</title><style>.m{color:#123456}</style></head>
<body><p class="m" id="marker">WRT-SELFTEST-MARKER</p>
<script>var wrtSelfTest="inline-ok";</script></body></html>''';

/// Menguji perekam di perangkat ini dengan halaman uji lokal (tanpa internet):
/// WebView tanpa tampilan, kait fetch/XHR, channel pesan, snapshot, ZIP, dan
/// penulisan berkas. TIDAK menguji lembar bagikan, unduh aset lewat proxy, atau
/// halaman nyata. Langkah yang gagal menghentikan langkah berikutnya.
Future<List<SelfTestStep>> runRecorderSelfTest() async {
  final steps = <SelfTestStep>[];
  final recorder = PageRecorder();
  final controller = WebViewController();

  Future<List<SelfTestStep>> done() async {
    try {
      if (recorder.recording) await recorder.cancel(controller);
    } catch (_) {}
    recorder.dispose();
    return steps;
  }

  // 1. WebView tanpa tampilan
  try {
    final loaded = Completer<void>();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.addJavaScriptChannel(
      'WrtRec',
      onMessageReceived: (m) => recorder.onMessage(m.message),
    );
    await controller.setNavigationDelegate(NavigationDelegate(
      onPageFinished: (_) {
        if (!loaded.isCompleted) loaded.complete();
      },
      onWebResourceError: (e) {
        if (e.isForMainFrame != false && !loaded.isCompleted) {
          loaded.completeError(StateError(e.description));
        }
      },
    ));
    await controller.loadHtmlString(_testHtml);
    await loaded.future.timeout(const Duration(seconds: 15));
    steps.add(const SelfTestStep('WebView tanpa tampilan memuat halaman uji', true,
        'onPageFinished terpanggil.'));
  } catch (e) {
    steps.add(SelfTestStep('WebView tanpa tampilan memuat halaman uji', false,
        '$e. Jika timeout, onPageFinished tidak terpanggil tanpa tampilan: '
            'diagnosa kebocoran proxy juga akan terpengaruh.'));
    return done();
  }

  // 2. Memasang kait
  try {
    await recorder.start(controller);
    steps.add(const SelfTestStep('Memasang kait fetch/XHR', true, 'JS berjalan.'));
  } catch (e) {
    steps.add(SelfTestStep('Memasang kait fetch/XHR', false, '$e'));
    return done();
  }

  // 3. Permintaan uji lewat fetch dan XHR (URL data:, tanpa jaringan)
  try {
    await controller.runJavaScript(
      "fetch('data:application/json,%7B%22a%22%3A1%7D').catch(function(){});"
      "var x=new XMLHttpRequest();x.open('GET','data:application/json,%5B1%5D');x.send();",
    );
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (recorder.requestCount < 2 && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  } catch (e) {
    steps.add(SelfTestStep('Menjalankan permintaan uji', false, '$e'));
    return done();
  }

  // 4. Snapshot lewat channel
  RecordingData rec;
  try {
    rec = await recorder.finish(controller);
  } catch (e) {
    steps.add(SelfTestStep('Snapshot halaman lewat channel pesan', false, '$e'));
    return done();
  }
  final html = (rec.snapshot['html'] as String?) ?? '';
  final htmlJs = (rec.snapshot['htmlJs'] as String?) ?? '';
  final inline = (rec.snapshot['inlineScripts'] as List?) ?? const [];
  final snapOk = html.contains('WRT-SELFTEST-MARKER') &&
      html.contains('color:#123456') &&
      !html.contains('<script') &&
      htmlJs.contains('wrtSelfTest') &&
      inline.any((s) => s is Map && '${s['text']}'.contains('inline-ok'));
  steps.add(SelfTestStep(
    'Snapshot halaman lewat channel pesan',
    snapOk,
    snapOk
        ? 'HTML ${html.length} B, HTML+skrip ${htmlJs.length} B, '
            '${inline.length} skrip inline.'
        : 'Isi snapshot tidak sesuai (html=${html.length} B, htmlJs='
            '${htmlJs.length} B, inline=${inline.length}).',
  ));

  // 5. Kait menangkap fetch dan XHR
  final reqs = rec.requests;
  final hasBody = reqs.where((r) => r.containsKey('body')).length;
  final hookOk = reqs.length >= 2 && hasBody >= 2;
  steps.add(SelfTestStep(
    'Kait fetch/XHR menangkap permintaan dan isi JSON',
    hookOk,
    '${reqs.length} permintaan tercatat, $hasBody dengan isi JSON '
        '(diharapkan 2 dan 2).',
  ));

  // 6. ZIP + penulisan berkas
  try {
    final bytes = buildRecordingZip(rec);
    final names = ZipDecoder().decodeBytes(bytes).files.map((f) => f.name).toSet();
    const need = {
      'index.html',
      'index-with-scripts.html',
      'js/inline-0.js',
      'data/page.json',
      'data/requests.json',
    };
    final missing = need.difference(names);
    final path = await saveRecordingZip(bytes, 'wrt-selftest.zip');
    final size = await File(path).length();
    try {
      await File(path).delete();
    } catch (_) {}
    steps.add(SelfTestStep(
      'ZIP disusun dan ditulis ke penyimpanan app',
      missing.isEmpty && size > 0,
      missing.isEmpty
          ? '${names.length} berkas, $size B.'
          : 'Berkas hilang: ${missing.join(', ')}.',
    ));
  } catch (e) {
    steps.add(SelfTestStep('ZIP disusun dan ditulis ke penyimpanan app', false, '$e'));
  }

  return done();
}
