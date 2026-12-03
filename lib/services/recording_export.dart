import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Menyimpan ZIP ke folder dokumen app (recordings/) dan mengembalikan path-nya.
Future<String> saveRecordingZip(List<int> bytes, String fileName) async {
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory('${base.path}/recordings');
  await dir.create(recursive: true);
  final file = File('${dir.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

/// Membuka lembar bagikan sistem (simpan ke Berkas/Drive, kirim, dll).
Future<void> shareRecordingZip(String path) async {
  await Share.shareXFiles(
    [XFile(path, mimeType: 'application/zip')],
    subject: 'Rekaman halaman WRT',
  );
}
