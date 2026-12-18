import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/shell_sandbox.dart';

void main() {
  group('checkCommand', () {
    test('permits plain allowlisted commands and arguments', () {
      expect(checkCommand('ls -la'), isNull);
      expect(checkCommand('grep halo catatan.txt'), isNull);
      expect(checkCommand('getprop ro.build.version.release'), isNull);
    });

    test('rejects empty input, unknown commands and shell syntax', () {
      expect(checkCommand('  '), isNotNull);
      expect(checkCommand('sh -c id'), isNotNull);
      for (final input in [
        'ls; id', 'ls | cat', 'cat $(id)', 'echo "hello"', 'cat a\\b',
        'cat ../outside', 'cat /etc/passwd', 'ls -/etc',
      ]) {
        expect(checkCommand(input), isNotNull, reason: input);
      }
    });

    test('limits command length', () {
      expect(checkCommand('echo ${List.filled(1001, 'a').join()}'), isNotNull);
    });
  });

  test('measureSandbox includes nested files but does not follow links', () async {
    final root = await Directory.systemTemp.createTemp('wrt-sandbox-test');
    addTearDown(() => root.delete(recursive: true));
    await File('${root.path}/a').writeAsString('1234');
    await Directory('${root.path}/nested').create();
    await File('${root.path}/nested/b').writeAsString('xyz');
    final usage = await measureSandbox(root);
    expect(usage.files, 2);
    expect(usage.bytes, 7);
    expect(usage.withinQuota, isTrue);
  });

  group('shell lewat chat Kopilot (/sh)', () {
    test('mengenali awalan /sh sebagai kata utuh', () {
      expect(isShellChatRequest('/sh ls -la'), isTrue);
      expect(isShellChatRequest('  /sh'), isTrue);
      expect(isShellChatRequest('/shx ls'), isFalse);
      expect(isShellChatRequest('sh ls'), isFalse);
      expect(isShellChatRequest('tolong /sh ls'), isFalse);
    });

    test('mengambil isi permintaan setelah /sh', () {
      expect(shellChatBody('/sh ls -la'), 'ls -la');
      expect(shellChatBody('/sh   hitung baris catatan.txt  '), 'hitung baris catatan.txt');
      expect(shellChatBody('/sh'), isEmpty);
    });

    test('bantuan menyebut perintah yang diizinkan dan persetujuan', () {
      expect(shellChatHelp, contains('/sh'));
      expect(shellChatHelp, contains('persetujuan'));
      for (final c in allowedCommands) {
        expect(shellChatHelp, contains(c));
      }
    });

    test('perintah dari /sh tetap melewati checkCommand', () {
      expect(checkCommand(shellChatBody('/sh ls -la')), isNull);
      expect(checkCommand(shellChatBody('/sh ls | grep a')), isNotNull);
      expect(checkCommand(shellChatBody('/sh cat /etc/passwd')), isNotNull);
    });
  });
}
