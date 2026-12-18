import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/saved_location.dart';

SavedLocation _l(String id, {bool fav = false}) =>
    SavedLocation(id: id, name: id, lat: 1, lng: 2, favorite: fav);

void main() {
  test('favorit di atas, urutan simpan terjaga di tiap kelompok', () {
    final s = sortSavedLocations([_l('a'), _l('b', fav: true), _l('c'), _l('d', fav: true)]);
    expect(s.map((e) => e.id), ['b', 'd', 'a', 'c']);
  });

  test('flag favorit tersimpan dan terbaca lewat JSON', () {
    final l = _l('x', fav: true);
    final back = SavedLocation.fromJsonString(l.toJsonString());
    expect(back.favorite, isTrue);
    expect(SavedLocation.fromJson({'id': 'y'}).favorite, isFalse);
  });

  test('copyWith mengubah favorit tanpa mengubah koordinat', () {
    final l = _l('z').copyWith(favorite: true);
    expect(l.favorite, isTrue);
    expect(l.lat, 1);
    expect(l.lng, 2);
  });
}
