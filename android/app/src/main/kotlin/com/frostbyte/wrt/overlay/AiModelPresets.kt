package com.frostbyte.wrt.overlay

/** Provider-specific model IDs offered in the native overlay model chooser. */
object AiModelPresets {
    class Preset(val label: String, val id: String, val provider: String, val pro: Boolean = false)

    val all: List<Preset> = listOf(
        Preset("GPT-4o mini", "gpt-4o-mini", "openai"),
        Preset("GPT-4.1 mini", "gpt-4.1-mini", "openai"),
        Preset("GPT-4o", "gpt-4o", "openai"),
        Preset("GPT-OSS 120B", "openai/gpt-oss-120b", "groq"),
        Preset("GPT-OSS 20B", "openai/gpt-oss-20b", "groq"),
        Preset("Gemini 3.8 Flash", "gemini-3.8-flash", "gemini"),
        Preset("Gemini 3.5 Flash-Lite", "gemini-3.5-flash-lite", "gemini"),
        Preset("GLM 5.3 Flash", "z-ai/glm-5.3-flash", "nvidia"),
        Preset("MiniMax M3.1 Flash", "minimaxai/minimax-m3.1-flash", "nvidia"),
        Preset("Nemotron 3 Ultra", "nvidia/nemotron-3-ultra-550b-a55b", "nvidia"),
        Preset("Laguna XS 2.1 (kode)", "poolside/laguna-xs-2.1", "nvidia"),
        Preset("Llama 3.1 8B Instruct", "@cf/meta/llama-3.1-8b-instruct", "cloudflare_worker"),
        Preset("GPT-OSS 20B", "@cf/openai/gpt-oss-20b", "cloudflare_worker"),
        Preset("GPT-OSS 120B", "@cf/openai/gpt-oss-120b", "cloudflare_worker"),
    )

    fun forProvider(provider: String): List<Preset> = all.filter { it.provider == provider }
    fun isPro(id: String): Boolean = all.firstOrNull { it.id == id }?.pro == true
    fun labelOf(id: String): String = all.firstOrNull { it.id == id }?.label ?: id
}
