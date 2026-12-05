import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

class CopilotMessage {
  final String role; // user | assistant
  String text;
  CopilotMessage(this.role, this.text);
}

class CopilotException implements Exception {
  final String message;
  CopilotException(this.message);
  @override
  String toString() => message;
}

/// Obrolan Kopilot AI lewat OpenRouter (streaming). Riwayat hanya di memori:
/// tidak disimpan ke disk dan hilang saat app ditutup.
class CopilotChat extends ChangeNotifier {
  static const defaultModel = 'openrouter/auto';
  static final _endpoint =
      Uri.parse('https://openrouter.ai/api/v1/chat/completions');

  static const _systemPrompt =
      'Kamu adalah Kopilot WRT, asisten di dalam aplikasi WRT (Wireless Rooted Tool) '
      'buatan frostbyte. Tech. Jawab ringkas dan jelas dalam bahasa Indonesia, kecuali '
      'pengguna memakai bahasa lain. Bantu menjelaskan fitur WRT: WRT Web (WebView dengan '
      'profil identitas, fingerprint, blokir WebRTC, proxy host:port), WRT Droid (daftar '
      'APK terinstal dan overlay status), serta lokasi custom (mock location). WRT bukan '
      'VPN dan tidak mengubah IMEI atau Android ID. Panel Kopilot punya tab "Diagnosa jaringan" '
      '(uji latensi, cek IP, log galat WebView, tombol perbaikan); jika pengguna mengirim '
      'hasilnya, jelaskan masalah utama dan langkah perbaikan secara ringkas. '
      'Jangan meminta password, API key, atau '
      'data pribadi pengguna.';

  final List<CopilotMessage> messages = [];
  bool busy = false;
  String? error;

  HttpClient? _client;
  bool _cancelled = false;

  Future<void> send(
    String text, {
    required String apiKey,
    required String model,
  }) async {
    final t = text.trim();
    if (t.isEmpty || busy) return;
    error = null;
    _cancelled = false;

    final history = List<CopilotMessage>.from(messages)
      ..add(CopilotMessage('user', t));
    final trimmed =
        history.length > 20 ? history.sublist(history.length - 20) : history;

    messages.add(CopilotMessage('user', t));
    final reply = CopilotMessage('assistant', '');
    messages.add(reply);
    busy = true;
    notifyListeners();

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    _client = client;
    try {
      final req = await client.postUrl(_endpoint);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${apiKey.trim()}');
      req.headers.set('X-Title', 'WRT');
      req.add(utf8.encode(jsonEncode({
        'model': model.trim().isEmpty ? defaultModel : model.trim(),
        'stream': true,
        'messages': [
          {'role': 'system', 'content': _systemPrompt},
          for (final m in trimmed) {'role': m.role, 'content': m.text},
        ],
      })));
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        final body = await res.transform(utf8.decoder).join();
        throw CopilotException(_errorFrom(res.statusCode, body));
      }

      var buffer = '';
      await for (final chunk in res.transform(utf8.decoder)) {
        buffer += chunk;
        int nl;
        while ((nl = buffer.indexOf('\n')) != -1) {
          final line = buffer.substring(0, nl).trim();
          buffer = buffer.substring(nl + 1);
          if (!line.startsWith('data:')) continue; // komentar keep-alive dll.
          final data = line.substring(5).trim();
          if (data.isEmpty || data == '[DONE]') continue;
          try {
            final j = jsonDecode(data);
            if (j is Map && j['error'] != null) {
              final e = j['error'];
              throw CopilotException(
                  'Model mengembalikan galat: ${e is Map ? e['message'] ?? e : e}');
            }
            final delta = j['choices']?[0]?['delta']?['content'];
            if (delta is String && delta.isNotEmpty) {
              reply.text += delta;
              notifyListeners();
            }
          } on CopilotException {
            rethrow;
          } catch (_) {
            // potongan JSON tidak lengkap/tak dikenal: lewati
          }
        }
      }
      if (reply.text.isEmpty && !_cancelled) {
        reply.text = '(Model tidak memberi jawaban. Coba model lain di Pengaturan.)';
      }
    } on TimeoutException {
      if (!_cancelled) error = 'Koneksi ke OpenRouter terlalu lama. Coba lagi.';
    } on SocketException {
      if (!_cancelled) error = 'Tidak ada koneksi internet.';
    } on CopilotException catch (e) {
      error = e.message;
    } catch (e) {
      if (!_cancelled) error = 'Gagal: $e';
    } finally {
      client.close(force: true);
      _client = null;
      if (reply.text.isEmpty) messages.remove(reply);
      busy = false;
      notifyListeners();
    }
  }

  void stop() {
    if (!busy) return;
    _cancelled = true;
    _client?.close(force: true);
  }

  void clear() {
    stop();
    messages.clear();
    error = null;
    notifyListeners();
  }

  static String _errorFrom(int code, String body) {
    String? detail;
    try {
      final j = jsonDecode(body);
      final e = j is Map ? j['error'] : null;
      if (e is Map && e['message'] != null) detail = '${e['message']}';
    } catch (_) {}
    switch (code) {
      case 401:
        return 'API key OpenRouter ditolak (401). Periksa key di Pengaturan.';
      case 402:
        return 'Kredit OpenRouter tidak cukup (402). Isi kredit atau pilih model gratis.';
      case 404:
        return 'Model tidak ditemukan (404). Periksa nama model di Pengaturan.';
      case 429:
        return 'Terlalu banyak permintaan (429). Tunggu sebentar lalu coba lagi.';
      default:
        return 'OpenRouter membalas $code${detail != null ? ': $detail' : ''}';
    }
  }
}
