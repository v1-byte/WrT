import '../services/ai_provider.dart';

/// Daftar model untuk provider AI masing-masing; ID tidak lagi memakai namespace OpenRouter.
class AiModelPreset {
  final String label;
  final String id;
  final AiProvider provider;
  const AiModelPreset(this.label, this.id, this.provider);
}

final List<AiModelPreset> aiModelPresets = [
  for (final provider in AiProvider.values)
    for (final model in provider.models)
      AiModelPreset(model.label, model.id, provider),
];
