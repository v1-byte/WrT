import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/proxy_entry.dart';

/// Daftar proxy di shared_preferences (tanpa rahasia) + kredensial di
/// penyimpanan terenkripsi (Android Keystore lewat flutter_secure_storage).
class ProxyStore {
  static const _kList = 'wrt_proxy_list_v1';
  static const _kFailover = 'wrt_proxy_failover';

  final FlutterSecureStorage _secure;
  ProxyStore([FlutterSecureStorage? secure])
      : _secure = secure ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  Future<List<ProxyEntry>> load() async {
    final p = await SharedPreferences.getInstance();
    return ProxyEntry.decodeList(p.getString(_kList));
  }

  Future<void> save(List<ProxyEntry> l) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kList, ProxyEntry.encodeList(l));
  }

  Future<bool> loadFailover() async =>
      (await SharedPreferences.getInstance()).getBool(_kFailover) ?? true;

  Future<void> saveFailover(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_kFailover, v);

  String _ck(String id) => 'wrt_proxy_cred_$id';

  Future<ProxyCredentials?> credentials(String id) async {
    try {
      final raw = await _secure.read(key: _ck(id));
      if (raw == null) return null;
      final i = raw.indexOf('\n');
      if (i < 0) return null;
      return ProxyCredentials(raw.substring(0, i), raw.substring(i + 1));
    } catch (_) {
      return null;
    }
  }

  /// Nama pengguna tidak boleh memuat baris baru (pemisah penyimpanan).
  Future<void> saveCredentials(String id, ProxyCredentials c) async {
    final u = c.username.replaceAll(RegExp(r'[\r\n]'), '');
    await _secure.write(key: _ck(id), value: '$u\n${c.password}');
  }

  Future<void> deleteCredentials(String id) async {
    try {
      await _secure.delete(key: _ck(id));
    } catch (_) {}
  }
}
