import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/identity_profile.dart';

class ProfileService {
  static const _keyProfiles = 'wrt_profiles';
  static const _keyActiveId = 'wrt_active_profile_id';
  final _uuid = const Uuid();

  Future<List<IdentityProfile>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_keyProfiles) ?? [];
    // Satu entri rusak tidak boleh membuat seluruh daftar profil hilang atau
    // aplikasi gagal membuka profil: entri yang tak terbaca dilewati, dan id
    // ganda dibuang.
    final list = <IdentityProfile>[];
    final seen = <String>{};
    for (final s in raw) {
      try {
        final p = IdentityProfile.fromJsonString(s);
        if (seen.add(p.id)) list.add(p);
      } catch (_) {
        continue;
      }
    }
    if (list.isEmpty) {
      final def = IdentityProfile.defaultProfile();
      await saveAll([def]);
      await setActiveId(def.id);
      return [def];
    }
    return list;
  }

  /// Id baru untuk profil hasil impor yang tidak punya id.
  String newId() => _uuid.v4();

  Future<void> saveAll(List<IdentityProfile> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _keyProfiles,
      list.map((p) => p.sanitized().toJsonString()).toList(),
    );
  }

  Future<String?> getActiveId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyActiveId);
  }

  Future<void> setActiveId(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyActiveId, id);
  }

  Future<IdentityProfile> getActive() async {
    final all = await loadAll();
    final id = await getActiveId();
    return all.firstWhere(
      (p) => p.id == id,
      orElse: () => all.isNotEmpty ? all.first : IdentityProfile.defaultProfile(),
    );
  }

  Future<IdentityProfile> create({String name = 'Profil Baru'}) async {
    final all = await loadAll();
    // Nama unik supaya beberapa profil baru tidak sama-sama "Profil Baru".
    var unique = name;
    for (var i = 2; all.any((p) => p.name == unique); i++) {
      unique = '$name $i';
    }
    final p = IdentityProfile(
      id: _uuid.v4(),
      name: unique,
      language: 'id-ID',
      timezone: 'Asia/Jakarta',
      blockWebRtc: true,
    ).sanitized();
    all.add(p);
    await saveAll(all);
    return p;
  }

  Future<void> update(IdentityProfile profile) async {
    final all = await loadAll();
    final idx = all.indexWhere((p) => p.id == profile.id);
    if (idx < 0) {
      // Dulu diam-diam tidak menyimpan lalu layar bilang "Profil disimpan".
      throw StateError('Profil tidak ditemukan (mungkin sudah dihapus)');
    }
    all[idx] = profile.sanitized();
    await saveAll(all);
  }

  Future<void> delete(String id) async {
    var all = await loadAll();
    if (all.length <= 1) return; // minimal 1 profil
    all = all.where((p) => p.id != id).toList();
    await saveAll(all);
    final active = await getActiveId();
    if (active == id) {
      await setActiveId(all.first.id);
    }
  }
}
