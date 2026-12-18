/// Providers supported by WRT's OpenAI-compatible Chat Completions client.
enum AiProvider {
  openAi,
  groq,
  gemini,
  nvidia,
  cloudflareWorker,
}

extension AiProviderDetails on AiProvider {
  String get id => switch (this) {
        AiProvider.openAi => 'openai',
        AiProvider.groq => 'groq',
        AiProvider.gemini => 'gemini',
        AiProvider.nvidia => 'nvidia',
        AiProvider.cloudflareWorker => 'cloudflare_worker',
      };

  String get label => switch (this) {
        AiProvider.openAi => 'OpenAI GPT',
        AiProvider.groq => 'Groq',
        AiProvider.gemini => 'Google Gemini',
        AiProvider.nvidia => 'NVIDIA NIM',
        AiProvider.cloudflareWorker => 'Cloudflare Worker / Workers AI',
      };

  String get defaultModel => switch (this) {
        AiProvider.openAi => 'gpt-4o-mini',
        AiProvider.groq => 'openai/gpt-oss-120b',
        AiProvider.gemini => 'gemini-3.8-flash',
        AiProvider.nvidia => 'z-ai/glm-5.3-flash',
        AiProvider.cloudflareWorker => '@cf/meta/llama-3.1-8b-instruct',
      };

  String get defaultBaseUrl => switch (this) {
        AiProvider.openAi => 'https://api.openai.com/v1',
        AiProvider.groq => 'https://api.groq.com/openai/v1',
        AiProvider.gemini =>
          'https://generativelanguage.googleapis.com/v1beta/openai',
        AiProvider.nvidia => 'https://integrate.api.nvidia.com/v1',
        AiProvider.cloudflareWorker => '',
      };

  static AiProvider fromId(String? value) => switch (value?.trim().toLowerCase()) {
        'groq' => AiProvider.groq,
        'gemini' || 'google' || 'google_gemini' => AiProvider.gemini,
        'nvidia' => AiProvider.nvidia,
        'cloudflare' || 'cloudflare_worker' || 'workers_ai' =>
          AiProvider.cloudflareWorker,
        _ => AiProvider.openAi,
      };

  List<AiModelOption> get models => switch (this) {
        AiProvider.openAi => const [
            AiModelOption('GPT-4o mini', 'gpt-4o-mini'),
            AiModelOption('GPT-4.1 mini', 'gpt-4.1-mini'),
            AiModelOption('GPT-4o', 'gpt-4o'),
          ],
        AiProvider.groq => const [
            AiModelOption('GPT-OSS 120B', 'openai/gpt-oss-120b'),
            AiModelOption('GPT-OSS 20B', 'openai/gpt-oss-20b'),
          ],
        AiProvider.gemini => const [
            AiModelOption('Gemini 3.8 Flash', 'gemini-3.8-flash'),
            AiModelOption('Gemini 3.5 Flash-Lite', 'gemini-3.5-flash-lite'),
          ],
        AiProvider.nvidia => const [
            AiModelOption('GLM 5.3 Flash', 'z-ai/glm-5.3-flash'),
            AiModelOption('MiniMax M3.1 Flash', 'minimaxai/minimax-m3.1-flash'),
            AiModelOption('Nemotron 3 Ultra', 'nvidia/nemotron-3-ultra-550b-a55b'),
            AiModelOption('Laguna XS 2.1 (kode)', 'poolside/laguna-xs-2.1'),
          ],
        AiProvider.cloudflareWorker => const [
            AiModelOption('Llama 3.1 8B Instruct', '@cf/meta/llama-3.1-8b-instruct'),
            AiModelOption('GPT-OSS 20B', '@cf/openai/gpt-oss-20b'),
            AiModelOption('GPT-OSS 120B', '@cf/openai/gpt-oss-120b'),
          ],
      };
}

class AiModelOption {
  final String label;
  final String id;
  const AiModelOption(this.label, this.id);
}

/// Validated details for one request. The user key is sent only as a bearer
/// credential to the explicitly selected HTTPS provider endpoint.
class AiRequestConfig {
  final AiProvider provider;
  final String apiKey;
  final String model;
  final String workerEndpoint;

  const AiRequestConfig({
    required this.provider,
    required this.apiKey,
    required this.model,
    this.workerEndpoint = '',
  });

  String get modelId => currentModel(provider, model);

  /// Penyesuaian body untuk model yang "berpikir" dulu: token penalarannya ikut
  /// memakan max_tokens, jadi beri ruang tambahan dan minta penalaran rendah.
  Map<String, dynamic> tune(Map<String, dynamic> body) {
    final reasons = (provider == AiProvider.groq && modelId.startsWith('openai/gpt-oss')) ||
        (provider == AiProvider.gemini && modelId.startsWith('gemini-3'));
    final max = body['max_tokens'];
    // NVIDIA: beri ruang saja; reasoning_effort tidak seragam antar model.
    if (provider == AiProvider.nvidia && max is int) {
      return {...body, 'max_tokens': max + 1024};
    }
    if (!reasons) return body;
    return {
      ...body,
      'reasoning_effort': 'low',
      if (max is int) 'max_tokens': max + 1024,
    };
  }

  Uri get chatCompletionsUri {
    if (provider != AiProvider.cloudflareWorker) {
      return Uri.parse('${provider.defaultBaseUrl}/chat/completions');
    }
    return normalizeWorkerEndpoint(workerEndpoint);
  }

  Map<String, String> get headers => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${apiKey.trim()}',
      };
}

/// Model kosong = bawaan provider. ID yang sudah dimatikan provider diganti,
/// supaya pengaturan lama tidak berujung galat 404.
String currentModel(AiProvider provider, String model) {
  final m = model.trim();
  if (m.isEmpty) return provider.defaultModel;
  return switch ((provider, m)) {
    (AiProvider.groq, 'llama-3.3-70b-versatile') => 'openai/gpt-oss-120b',
    (AiProvider.groq, 'llama-3.1-8b-instant') => 'openai/gpt-oss-20b',
    (AiProvider.gemini, 'gemini-2.5-flash' || 'gemini-2.5-pro') => 'gemini-3.8-flash',
    _ => m,
  };
}

/// Accept a Workers AI base URL, a Worker URL, or a complete chat endpoint.
/// For direct Workers AI access the URL must include the account ID, e.g.
/// https://api.cloudflare.com/client/v4/accounts/<id>/ai/v1.
Uri normalizeWorkerEndpoint(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const FormatException(
      'Masukkan URL HTTPS Cloudflare Worker/Workers AI yang valid.',
    );
  }
  var path = uri.path.replaceFirst(RegExp(r'/+$'), '');
  if (!path.endsWith('/chat/completions')) {
    path = path.endsWith('/v1')
        ? '$path/chat/completions'
        : '$path/v1/chat/completions';
  }
  return uri.replace(path: path);
}
