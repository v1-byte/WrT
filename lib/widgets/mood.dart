import 'package:flutter/material.dart';
import '../services/ip_guard.dart' show GuardLevel;

/// Suasana animasi yang mengikuti status nyata aplikasi.
///
/// - [idle]   : belum ada data / siaga. Warna tema, gerak pelan.
/// - [active] : ada yang sedang berjalan (overlay, lokasi tiruan). Gerak cepat.
/// - [ok]     : pemeriksaan terakhir aman. Hijau.
/// - [warn]   : ada peringatan. Oranye.
/// - [error]  : galat atau kebocoran. Merah.
enum Mood { idle, active, ok, warn, error }

const Color kMoodOk = Color(0xFF43A047);
const Color kMoodWarn = Color(0xFFFFA726);
const Color kMoodError = Color(0xFFE53935);

extension MoodX on Mood {
  /// Warna untuk suasana ini. [base] dipakai bila suasana tidak mengubah warna.
  Color tint(Color base) {
    switch (this) {
      case Mood.ok:
        return kMoodOk;
      case Mood.warn:
        return kMoodWarn;
      case Mood.error:
        return kMoodError;
      case Mood.idle:
      case Mood.active:
        return base;
    }
  }

  /// Pengali kecepatan gerak (1 = laju siaga).
  double get speed {
    switch (this) {
      case Mood.idle:
        return 1;
      case Mood.active:
        return 3.2;
      case Mood.ok:
        return 1.5;
      case Mood.warn:
        return 1.2;
      case Mood.error:
        return 1;
    }
  }
}

/// Suasana dari hasil Penjaga IP terakhir. null = belum pernah diperiksa.
Mood moodFromGuard(GuardLevel? level) {
  switch (level) {
    case null:
      return Mood.idle;
    case GuardLevel.ok:
      return Mood.ok;
    case GuardLevel.warn:
      return Mood.warn;
    case GuardLevel.block:
      return Mood.error;
  }
}

/// Suasana banner WRT Droid dari kondisi nyata.
/// Galat menang atas segalanya, lalu aktif bila overlay / lokasi tiruan hidup.
Mood moodForDroid({required bool hasError, required bool nativeActive}) {
  if (hasError) return Mood.error;
  return nativeActive ? Mood.active : Mood.idle;
}
