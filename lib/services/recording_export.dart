import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

// Dua folder terpisah di dokumen app:
//   recordings/  -> ZIP dari rekam halaman (fitur "Rekam halaman")
//   har/         -> berkas HAR dari fitur HAR (rekam jaringan)
// Keduanya tidak pernah bercampur di satu daftar.

Future<Directory> recordingsDir() async {
  final base = await getApplicationDocumentsDirectory();
  return Directory('${base.path}/recordings');
}

Future<Directory> harDir() async {
  final base = await getApplicationDocumentsDirectory();
  return Directory('${base.path}/har');
}

// ---- ZIP rekam halaman ----

/// Menyimpan ZIP ke recordings/ dan mengembalikan path-nya.
Future<String> saveRecordingZip(List<int> bytes, String fileName) async {
  final dir = await recordingsDir();
  await dir.create(recursive: true);
  final file = File('${dir.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

/// Membuka lembar bagikan sistem untuk ZIP rekam halaman.
Future<void> shareRecordingZip(String path) async {
  await Share.shareXFiles(
    [XFile(path, mimeType: 'application/zip')],
    subject: 'Rekaman halaman WRT',
  );
}

// ---- HAR (rekam jaringan) ----

/// Menyimpan HAR 1.2 ke har/ dan mengembalikan path-nya. Hanya menulis
/// berkas; membagikannya adalah langkah terpisah ([shareHarFile]).
Future<String> saveHarFile(String contents, String fileName) async {
  final dir = await harDir();
  await dir.create(recursive: true);
  final file = File('${dir.path}/$fileName');
  await file.writeAsString(contents, flush: true);
  return file.path;
}

/// Membuka lembar bagikan sistem untuk satu berkas HAR.
Future<void> shareHarFile(String path) async {
  await Share.shareXFiles(
    [XFile(path, mimeType: 'application/json')],
    subject: 'Rekaman jaringan HAR WRT',
  );
}

/// Memindahkan .har lama yang tersimpan di recordings/ (versi sebelumnya
/// menyimpannya di sana) ke har/. Aman dipanggil berulang. Mengembalikan
/// jumlah berkas yang dipindahkan.
Future<int> migrateLegacyHarFiles() async {
  final old = await recordingsDir();
  if (!await old.exists()) return 0;
  final legacy = <File>[];
  for (final e in await old.list(followLinks: false).toList()) {
    if (e is File && e.path.toLowerCase().endsWith('.har')) legacy.add(e);
  }
  if (legacy.isEmpty) return 0;
  final target = await harDir();
  await target.create(recursive: true);
  var moved = 0;
  for (final f in legacy) {
    final name = f.uri.pathSegments.last;
    var dest = '${target.path}/$name';
    if (await File(dest).exists()) {
      dest = '${target.path}/migrated_${DateTime.now().millisecondsSinceEpoch}_$name';
    }
    try {
      await f.rename(dest);
      moved++;
    } catch (_) {}
  }
  return moved;
}

// ---- Pengelolaan berkas ----

class RecordingFile {
  RecordingFile(this.file, this.size, this.modified);
  final File file;
  final int size;
  final DateTime modified;

  String get path => file.path;
  String get name => file.uri.pathSegments.last;
}

Future<List<RecordingFile>> _listIn(Directory dir, String ext) async {
  if (!await dir.exists()) return [];
  final out = <RecordingFile>[];
  await for (final f in dir.list(followLinks: false)) {
    if (f is! File) continue;
    if (!f.path.toLowerCase().endsWith(ext)) continue;
    try {
      final st = await f.stat();
      out.add(RecordingFile(f, st.size, st.modified));
    } catch (_) {}
  }
  out.sort((a, b) => b.modified.compareTo(a.modified));
  return out;
}

/// Semua ZIP rekam halaman di recordings/, terbaru dulu.
Future<List<RecordingFile>> listRecordingFiles() async => _listIn(await recordingsDir(), '.zip');

/// Semua berkas HAR di har/, terbaru dulu. Memindahkan berkas lama dulu.
Future<List<RecordingFile>> listHarFiles() async {
  try {
    await migrateLegacyHarFiles();
  } catch (_) {}
  return _listIn(await harDir(), '.har');
}

Future<void> _deleteIn(String path, Directory dir) async {
  final f = File(path);
  if (f.parent.absolute.path != dir.absolute.path) {
    throw ArgumentError('Berkas di luar folder: $path');
  }
  if (await f.exists()) await f.delete();
}

/// Menghapus satu ZIP rekam halaman (hanya bila berada langsung di recordings/).
Future<void> deleteRecordingFile(String path) async => _deleteIn(path, await recordingsDir());

/// Menghapus satu berkas HAR (hanya bila berada langsung di har/).
Future<void> deleteHarFile(String path) async => _deleteIn(path, await harDir());

/// Menghapus semua berkas di [dir] yang berakhiran [ext]. Mengembalikan jumlah terhapus.
Future<int> deleteAllIn(Directory dir, String ext) async {
  var n = 0;
  for (final r in await _listIn(dir, ext)) {
    try {
      await r.file.delete();
      n++;
    } catch (_) {}
  }
  return n;
}
