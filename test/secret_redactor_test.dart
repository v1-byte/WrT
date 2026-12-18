import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/secret_redactor.dart';

void main() {
  const jwt = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U';

  test('nama key: rahasia per kata, bukan substring', () {
    for (final k in [
      'access_token', 'api_key', 'X-Api-Key', 'APIKey', 'sessionId', 'JSESSIONID', 'session',
      'password', 'passwordHash', 'csrfToken', 'Authorization', 'client_secret', 'X-Amz-Signature',
    ]) {
      expect(SecretRedactor.isSecretKey(k), isTrue, reason: k);
    }
    for (final k in [
      'sessionCount', 'session_start', 'tokenType', 'token_type', 'hasPassword',
      'password_min_length', 'author', 'q', 'key', 'secretary', 'design',
    ]) {
      expect(SecretRedactor.isSecretKey(k), isFalse, reason: k);
    }
  });

  test('nilai: JWT, Bearer, kunci vendor dan string acak disamarkan walau key netral', () {
    expect(SecretRedactor.redactValue(jwt), SecretRedactor.jwtMarker);
    expect(SecretRedactor.redactValue('x $jwt y'), 'x ${SecretRedactor.jwtMarker} y');
    expect(SecretRedactor.redactValue('Bearer abcdefghijklmnop'), 'Bearer [redacted]');
    expect(SecretRedactor.redactValue('sk-abcdefghijklmnopqrstuvwx'), SecretRedactor.tokenMarker);
    expect(SecretRedactor.redactValue('AKIAABCDEFGHIJKLMNOP'), SecretRedactor.tokenMarker);
    expect(SecretRedactor.redactValue('Zx9Qw3Er7Ty1Ui5Op2As8Df4Gh6Jk0LmNb'), SecretRedactor.tokenMarker);
  });

  test('nilai biasa, hash hex dan UUID tidak disentuh', () {
    for (final v in [
      'Hello world this is fine',
      'basic understanding of things',
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      '123e4567-e89b-12d3-a456-426614174000',
      'https://example.test/path/to/page',
    ]) {
      expect(SecretRedactor.redactValue(v), v, reason: v);
    }
  });

  test('path: segmen sesudah pemicu, parameter matriks, JWT di path', () {
    expect(SecretRedactor.redactPathSegments(['reset-password', 'Ab12Cd34Ef56Gh78']),
        ['reset-password', '[redacted]']);
    expect(SecretRedactor.redactPathSegments(['cart;jsessionid=ABC123']), ['cart;jsessionid=[redacted]']);
    expect(SecretRedactor.redactPathSegments(['verify', jwt]), ['verify', SecretRedactor.jwtMarker]);
    expect(SecretRedactor.redactPathSegments(['api', 'v1', 'users', '42']), isNull);
    expect(SecretRedactor.redactPathSegments(['download', 'app-release-v1.2.3.apk']), isNull);
  });

  test('JSON: key rahasia disamarkan kecuali null/bool; counter tetap', () {
    final out = SecretRedactor.redactJson({
      'sessionCount': 3,
      'session': 'abc',
      'note': 'Bearer abcdefghijklmnop',
      'hasPassword': true,
      'password': null,
      'nested': [
        {'id': jwt}
      ],
    });
    expect(out, {
      'sessionCount': 3,
      'session': '[redacted]',
      'note': 'Bearer [redacted]',
      'hasPassword': true,
      'password': null,
      'nested': [
        {'id': SecretRedactor.jwtMarker}
      ],
    });
  });

  test('redactText: teks bebas, spasi terjaga, token di antara kata disamarkan', () {
    expect(SecretRedactor.redactText('Halo dunia'), 'Halo dunia');
    expect(SecretRedactor.redactText('pakai Bearer abcdefghijklmnop ya'),
        'pakai Bearer [redacted] ya');
    expect(SecretRedactor.redactText('a  $jwt\nb'), 'a  ${SecretRedactor.jwtMarker}\nb');
    expect(
        SecretRedactor.redactText('kunci: (Zx9Qw3Er7Ty1Ui5Op2As8Df4Gh6Jk0LmNb), selesai'),
        'kunci: (${SecretRedactor.tokenMarker}), selesai');
    expect(SecretRedactor.redactText('basic understanding of things'),
        'basic understanding of things');
  });
}
