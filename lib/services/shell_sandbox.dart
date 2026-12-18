import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'secret_redactor.dart';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// Perintah yang diizinkan. Dijalankan langsung dari /system/bin TANPA shell,
/// jadi tidak ada pipa, pengalihan, atau perintah berantai.
const allowedCommands = {
  'ls', 'cat', 'head', 'tail', 'wc', 'grep', 'sha256sum', 'md5sum', 'stat', 'du',
  'df', 'date', 'id', 'uname', 'getprop', 'echo', 'mkdir', 'touch', 'cp', 'mv', 'rm',
};

const int sandboxMaxFiles = 200;
const int sandboxMaxBytes = 10 * 1024 * 1024;

/// Parse shell-like input without expanding or executing shell syntax.
/// Quotes/escapes are rejected rather than interpreted; only whitespace splits args.
String? checkCommand(String line) {
  final input = line.trim();
  if (input.isEmpty) return 'Perintah kosong.';
  if (input.length > 1000) return 'Perintah terlalu panjang.';
  if (input.contains(RegExp(r'''[;&|<>$`\\"'*?\n\r~()]'''))) {
    return 'Karakter shell tidak diizinkan.';
  }
  final parts = input.split(RegExp(r'\s+'));
  if (!allowedCommands.contains(parts.first)) return 'Perintah tidak ada di daftar izin: ${parts.first}';
  for (final a in parts.skip(1)) {
    if (a.startsWith('/') || a.split('/').contains('..') || a.contains('=/') ||
        (a.startsWith('-') && a.contains('/'))) {
      return 'Hanya jalur di dalam folder sandbox: $a';
    }
    if (a.startsWith('-') && !RegExp(r'^-[A-Za-z0-9-]+(?:=.*)?$').hasMatch(a)) {
      return 'Opsi tidak valid: $a';
    }
  }
  return null;
}

class SandboxUsage {
  final int files;
  final int bytes;
  const SandboxUsage(this.files, this.bytes);
  bool get withinQuota => files <= sandboxMaxFiles && bytes <= sandboxMaxBytes;
}

Future<SandboxUsage> measureSandbox(Directory dir) async {
  var files = 0, bytes = 0;
  if (!await dir.exists()) return const SandboxUsage(0, 0);
  await for (final e in dir.list(recursive: true, followLinks: false)) {
    if (e is File) {
      files++;
      bytes += await e.length();
    } else if (e is Link) {
      files++;
    }
  }
  return SandboxUsage(files, bytes);
}

class SandboxRun {
  Process? _process;
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _process?.kill(ProcessSignal.sigkill);
  }

  Future<String> run(String line, String dir, {Duration limit = const Duration(seconds: 10)}) async {
    final denied = checkCommand(line);
    if (denied != null) return 'Ditolak: $denied';
    final parts = line.trim().split(RegExp(r'\s+'));
    final p = _process = await Process.start('/system/bin/${parts.first}', parts.sublist(1),
        workingDirectory: dir,
        environment: {'PATH': '/system/bin', 'HOME': dir},
        includeParentEnvironment: false);
    if (_cancelled) p.kill(ProcessSignal.sigkill);
    unawaited(p.stdin.close());
    final out = StringBuffer();
    Future<void> collect(Stream<List<int>> s) =>
        s.transform(const Utf8Decoder(allowMalformed: true)).forEach((t) {
          if (out.length < 4000) {
            final left = 4000 - out.length;
            out.write(t.length > left ? t.substring(0, left) : t);
          }
        });
    var timedOut = false;
    final timer = Timer(limit, () {
      timedOut = true;
      p.kill(ProcessSignal.sigkill);
    });
    await Future.wait([collect(p.stdout), collect(p.stderr)]);
    final code = await p.exitCode;
    timer.cancel();
    final note = _cancelled ? 'dibatalkan' : (timedOut ? 'batas waktu' : 'kode keluar $code');
    return '$out\n[$note]';
  }
}

/// Contoh perintah yang lolos [checkCommand]. Diisi ke kolom perintah saat diketuk.
const sandboxExamples = [
  ('Lihat isi folder', 'ls -la'),
  ('Buat folder', 'mkdir proyek'),
  ('Buat berkas kosong', 'touch catatan.txt'),
  ('Lihat isi berkas', 'cat catatan.txt'),
  ('Hitung baris', 'wc -l catatan.txt'),
  ('Cari kata', 'grep halo catatan.txt'),
  ('Sidik SHA-256', 'sha256sum catatan.txt'),
  ('Info berkas', 'stat catatan.txt'),
  ('Ukuran folder', 'du -h'),
  ('Sisa ruang', 'df -h'),
  ('Tanggal sekarang', 'date'),
  ('Info sistem', 'uname -a'),
  ('Versi Android', 'getprop ro.build.version.release'),
];

const _historyKey = 'wrt_shell_history';

/// Riwayat perintah (termasuk yang ditolak), terbaru di depan, maksimal 30.
/// Perintah dicatat setelah disamarkan, jadi nilai rahasia tidak ikut tersimpan.
Future<List<String>> readShellHistory() async {
  final p = await SharedPreferences.getInstance();
  return p.getStringList(_historyKey) ?? [];
}

Future<void> addShellHistory(String line, String verdict) async {
  final p = await SharedPreferences.getInstance();
  final safe = SecretRedactor.redactValue(line.trim());
  final entry = '${DateTime.now().toIso8601String()}|$verdict|$safe';
  final old = p.getStringList(_historyKey) ?? [];
  await p.setStringList(_historyKey, [entry, ...old].take(30).toList());
}

/// Pecah entri riwayat kembali menjadi (waktu, verdict, perintah).
(String, String, String) parseShellHistory(String entry) {
  final a = entry.indexOf('|'), b = entry.indexOf('|', a + 1);
  if (a < 0 || b < 0) return ('', '', entry);
  return (entry.substring(0, a), entry.substring(a + 1, b), entry.substring(b + 1));
}

/// Folder sandbox di dokumen aplikasi (dibuat bila belum ada). Semua perintah shell
/// dijalankan di sini, dari Kopilot (/sh) maupun dari agen AICC.
Future<Directory> sandboxDirectory() async {
  final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/sandbox');
  await dir.create(recursive: true);
  return dir;
}

String formatSandboxSize(int b) => b < 1024
    ? '$b B'
    : b < 1048576
        ? '${(b / 1024).toStringAsFixed(1)} KB'
        : '${(b / 1048576).toStringAsFixed(1)} MB';

/// Awalan di kolom chat Kopilot yang memulai permintaan shell.
const shellChatPrefix = '/sh';

/// true bila [text] diawali "/sh" sebagai kata utuh ("/sh ls", "/sh", bukan "/shx").
bool isShellChatRequest(String text) => RegExp(r'^/sh(\s|$)').hasMatch(text.trim());

/// Isi permintaan setelah "/sh" (kosong bila hanya "/sh").
String shellChatBody(String text) => text.trim().substring(shellChatPrefix.length).trim();

final shellChatHelp = 'Shell sandbox ada di chat ini. Ketik "/sh" lalu perintah, mis. "/sh ls -la", '
    'atau minta dengan kata biasa, mis. "/sh hitung baris catatan.txt". '
    'Perintah terbatas (${allowedCommands.join(', ')}), hanya di folder sandbox, tanpa pipa atau jalur absolut, '
    'dan SELALU menunggu persetujuan Anda sebelum dijalankan.';
