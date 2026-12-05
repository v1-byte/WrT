import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

/// Pilihan jeda sebelum kunci diminta lagi (detik). 0 = setiap kali app
/// kembali dari latar belakang.
const lockGraceOptions = [0, 30, 60, 300];

String lockGraceLabel(int s) => switch (s) {
      0 => 'Langsung',
      30 => '30 dtk',
      60 => '1 mnt',
      300 => '5 mnt',
      _ => '$s dtk',
    };

/// Murni: apakah app harus dikunci saat kembali ke latar depan?
/// [pausedAt] null (tidak pernah ke latar belakang) -> tidak dikunci ulang.
bool shouldRelock({
  required bool enabled,
  required DateTime? pausedAt,
  required DateTime now,
  required int graceSeconds,
}) {
  if (!enabled || pausedAt == null) return false;
  final away = now.difference(pausedAt);
  if (away.isNegative) return true; // jam mundur: anggap tidak aman
  return away.inSeconds >= graceSeconds;
}

/// Selama prompt autentikasi tampil, Android menjeda app (mis. layar PIN
/// perangkat). Itu tidak boleh dihitung sebagai "keluar dari app".
class LockSuppress {
  static int _n = 0;
  static bool get active => _n > 0;

  static Future<T> run<T>(Future<T> Function() f) async {
    _n++;
    try {
      return await f();
    } finally {
      _n--;
    }
  }
}

enum AuthOutcome { success, failed, cancelled, unavailable }

/// Pembungkus autentikasi agar bisa diganti di tes.
abstract class Authenticator {
  /// Perangkat punya kunci layar / biometrik yang bisa dipakai.
  Future<bool> isAvailable();
  Future<AuthOutcome> authenticate(String reason);
}

class LocalAuthenticator implements Authenticator {
  final LocalAuthentication _auth = LocalAuthentication();

  @override
  Future<bool> isAvailable() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<AuthOutcome> authenticate(String reason) async {
    try {
      final ok = await LockSuppress.run(() => _auth.authenticate(
            localizedReason: reason,
            options: const AuthenticationOptions(
              // Sidik jari / wajah, dengan PIN / pola / sandi perangkat sebagai cadangan.
              biometricOnly: false,
              stickyAuth: true,
            ),
          ));
      return ok ? AuthOutcome.success : AuthOutcome.cancelled;
    } on PlatformException catch (e) {
      final c = e.code;
      if (c == 'NotAvailable' || c == 'NotEnrolled' || c == 'PasscodeNotSet') {
        return AuthOutcome.unavailable;
      }
      return AuthOutcome.failed;
    } catch (_) {
      return AuthOutcome.failed;
    }
  }
}
