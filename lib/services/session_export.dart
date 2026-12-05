import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../utils/app_version.dart';
import 'session_history.dart';

/// Menulis riwayat sesi ke berkas sementara dan membuka lembar bagikan.
Future<void> shareSessions(List<SessionRecord> list, {required bool csv}) async {
  final dir = await getTemporaryDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final f = File('${dir.path}/wrt_sesi_$stamp.${csv ? 'csv' : 'json'}');
  await f.writeAsString(
    csv ? exportSessionsCsv(list) : exportSessionsJson(list, appVersion: kAppVersion),
    flush: true,
  );
  await Share.shareXFiles(
    [XFile(f.path, mimeType: csv ? 'text/csv' : 'application/json')],
    subject: 'Riwayat sesi WRT',
  );
}
