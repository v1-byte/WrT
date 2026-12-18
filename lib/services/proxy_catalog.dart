import 'dart:math' as math;

import '../models/proxy_entry.dart';
import '../models/saved_location.dart';

/// Satu baris katalog IP: proxy + jarak ke lokasi aktif (bila keduanya punya koordinat).
class CatalogItem {
  final ProxyEntry entry;
  final double? km;
  const CatalogItem(this.entry, this.km);

  String get text {
    final parts = <String>[entry.label];
    final loc = entry.locName?.trim();
    if (loc != null && loc.isNotEmpty) parts.add(loc);
    if (km != null) parts.add(ProxyCatalog.formatKm(km!));
    return parts.join(' · ');
  }
}

/// Katalog IP = daftar Manajer Proxy yang diberi lokasi. Urutan saran: terdekat
/// ke lokasi aktif dulu, yang tanpa lokasi di bawah (urutan aslinya dipertahankan).
class ProxyCatalog {
  ProxyCatalog._();

  static double haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0088;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(lat2 - lat1);
    final dLng = rad(lng2 - lng1);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLng / 2), 2);
    return 2 * r * math.asin(math.min(1, math.sqrt(a)));
  }

  static String formatKm(double km) {
    if (km < 1) return '<1 km';
    if (km < 100) return '${km.toStringAsFixed(0)} km';
    return '${((km / 10).round() * 10)} km';
  }

  static List<CatalogItem> sorted(List<ProxyEntry> list, ActiveLocation? at) {
    final rows = <_Row>[];
    for (var i = 0; i < list.length; i++) {
      final e = list[i];
      final km = (at != null && e.lat != null && e.lng != null)
          ? haversineKm(at.lat, at.lng, e.lat!, e.lng!)
          : null;
      rows.add(_Row(i, CatalogItem(e, km)));
    }
    rows.sort((a, b) {
      final ak = a.item.km, bk = b.item.km;
      if (ak != null && bk != null) {
        final c = ak.compareTo(bk);
        return c != 0 ? c : a.index.compareTo(b.index);
      }
      if (ak != null) return -1;
      if (bk != null) return 1;
      return a.index.compareTo(b.index);
    });
    return [for (final r in rows) r.item];
  }
}

class _Row {
  final int index;
  final CatalogItem item;
  const _Row(this.index, this.item);
}
