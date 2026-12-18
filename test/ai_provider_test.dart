import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/ai_provider.dart';

void main() {
  group('AI provider request configuration', () {
    test('uses official OpenAI-compatible endpoints and defaults', () {
      final openAi = AiRequestConfig(
        provider: AiProvider.openAi,
        apiKey: 'openai-key',
        model: '',
      );
      final groq = AiRequestConfig(
        provider: AiProvider.groq,
        apiKey: 'groq-key',
        model: '',
      );
      final gemini = AiRequestConfig(
        provider: AiProvider.gemini,
        apiKey: 'gemini-key',
        model: '',
      );

      expect(openAi.chatCompletionsUri.toString(),
          'https://api.openai.com/v1/chat/completions');
      expect(openAi.modelId, 'gpt-4o-mini');
      expect(groq.chatCompletionsUri.toString(),
          'https://api.groq.com/openai/v1/chat/completions');
      expect(groq.modelId, 'openai/gpt-oss-120b');
      expect(gemini.chatCompletionsUri.toString(),
          'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions');
      expect(gemini.modelId, 'gemini-3.8-flash');
      expect(gemini.headers['Authorization'], 'Bearer gemini-key');
    });

    test('replaces retired model ids and leaves room for reasoning', () {
      expect(currentModel(AiProvider.groq, 'llama-3.3-70b-versatile'),
          'openai/gpt-oss-120b');
      expect(currentModel(AiProvider.gemini, 'gemini-2.5-pro'), 'gemini-3.8-flash');
      const groq = AiRequestConfig(
          provider: AiProvider.groq, apiKey: 'k', model: '');
      expect(groq.tune({'max_tokens': 320})['max_tokens'], 1344);
      const openAi = AiRequestConfig(
          provider: AiProvider.openAi, apiKey: 'k', model: '');
      expect(openAi.tune({'max_tokens': 320}), {'max_tokens': 320});
    });

    test('NVIDIA NIM uses its OpenAI-compatible endpoint', () {
      const nv = AiRequestConfig(
          provider: AiProvider.nvidia, apiKey: 'k', model: '');
      expect(nv.chatCompletionsUri.toString(),
          'https://integrate.api.nvidia.com/v1/chat/completions');
      expect(nv.modelId, 'z-ai/glm-5.3-flash');
      expect(nv.tune({'max_tokens': 320}), {'max_tokens': 1344});
      expect(AiProviderDetails.fromId('nvidia'), AiProvider.nvidia);
    });

    test('normalizes Workers AI base URLs and complete Worker endpoints', () {
      expect(
        normalizeWorkerEndpoint(
          'https://api.cloudflare.com/client/v4/accounts/acct/ai/v1',
        ).toString(),
        'https://api.cloudflare.com/client/v4/accounts/acct/ai/v1/chat/completions',
      );
      expect(
        normalizeWorkerEndpoint('https://ai.example.workers.dev/v1/chat/completions')
            .toString(),
        'https://ai.example.workers.dev/v1/chat/completions',
      );
      expect(
        normalizeWorkerEndpoint('https://ai.example.workers.dev')
            .toString(),
        'https://ai.example.workers.dev/v1/chat/completions',
      );
    });

    test('rejects insecure or credential-bearing Worker URLs', () {
      expect(() => normalizeWorkerEndpoint('http://worker.example'),
          throwsFormatException);
      expect(
        () => normalizeWorkerEndpoint('https://user:pass@worker.example/v1'),
        throwsFormatException,
      );
      expect(
        () => normalizeWorkerEndpoint('https://worker.example/v1?token=secret'),
        throwsFormatException,
      );
    });
  });
}
