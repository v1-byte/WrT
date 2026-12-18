package com.frostbyte.wrt.overlay

import java.net.URI
import java.net.URL

/** OpenAI-compatible Chat Completions endpoints used by all native overlay AI calls. */
object AiEndpoint {
    fun provider(ctx: android.content.Context): String = AiPrefs.provider(ctx)

    fun label(ctx: android.content.Context): String = label(provider(ctx))

    fun label(provider: String): String = when (provider) {
        "groq" -> "Groq"
        "gemini" -> "Google Gemini"
        "nvidia" -> "NVIDIA NIM"
        "cloudflare_worker" -> "Cloudflare Worker / Workers AI"
        else -> "OpenAI GPT"
    }

    fun defaultModel(provider: String): String = when (provider) {
        "groq" -> "openai/gpt-oss-120b"
        "gemini" -> "gemini-3.8-flash"
        "nvidia" -> "z-ai/glm-5.3-flash"
        "cloudflare_worker" -> "@cf/meta/llama-3.1-8b-instruct"
        else -> "gpt-4o-mini"
    }

    /** Model kosong = bawaan; ID yang sudah dimatikan provider diganti (hindari 404). */
    fun currentModel(provider: String, model: String): String = when {
        model.isBlank() || model.startsWith("openrouter/") -> defaultModel(provider)
        provider == "groq" && model == "llama-3.3-70b-versatile" -> "openai/gpt-oss-120b"
        provider == "groq" && model == "llama-3.1-8b-instant" -> "openai/gpt-oss-20b"
        provider == "gemini" && (model == "gemini-2.5-flash" || model == "gemini-2.5-pro") -> "gemini-3.8-flash"
        else -> model
    }

    /** Model yang "berpikir" memakai max_tokens untuk penalaran: beri ruang dan minta penalaran rendah. */
    fun tune(ctx: android.content.Context, body: org.json.JSONObject): org.json.JSONObject =
        tune(provider(ctx), body)

    fun tune(provider: String, body: org.json.JSONObject): org.json.JSONObject {
        val model = body.optString("model")
        val reasons = (provider == "groq" && model.startsWith("openai/gpt-oss")) ||
            (provider == "gemini" && model.startsWith("gemini-3"))
        if (provider == "nvidia" && body.has("max_tokens")) {
            body.put("max_tokens", body.getInt("max_tokens") + 1024)
        }
        if (reasons) {
            body.put("reasoning_effort", "low")
            if (body.has("max_tokens")) body.put("max_tokens", body.getInt("max_tokens") + 1024)
        }
        return body
    }

    /**
     * Fitur terstruktur yang DICOBA per provider. Tidak ada daftar model yang dipatok: bila provider/model
     * menolak, [AiAgent] menurunkan fitur itu otomatis dan mengingatnya selama tugas berjalan.
     * Worker Cloudflare (URL bebas, model tak dikenal) hanya memakai teks biasa.
     */
    fun supportsTools(provider: String): Boolean = provider != "cloudflare_worker"
    fun supportsJsonMode(provider: String): Boolean = provider == "openai" || provider == "groq" || provider == "gemini"
    fun supportsImages(provider: String): Boolean = provider != "cloudflare_worker"

    /** Terapkan tool-calling dan/atau JSON mode ke [body] sesuai fitur yang masih dipakai. */
    fun applyStructured(body: org.json.JSONObject, tools: Boolean, jsonMode: Boolean, vision: Boolean): org.json.JSONObject {
        if (tools) {
            body.put("tools", AgentReply.toolSpec(vision))
            body.put("tool_choice", AgentReply.toolChoice())
        } else if (jsonMode) {
            body.put("response_format", org.json.JSONObject().put("type", "json_object"))
        }
        return body
    }

    fun url(ctx: android.content.Context): URL = url(provider(ctx), AiPrefs.workerEndpoint(ctx))

    fun url(provider: String, workerEndpoint: String): URL {
        if (provider != "cloudflare_worker") {
            val base = when (provider) {
                "groq" -> "https://api.groq.com/openai/v1"
                "gemini" -> "https://generativelanguage.googleapis.com/v1beta/openai"
                "nvidia" -> "https://integrate.api.nvidia.com/v1"
                else -> "https://api.openai.com/v1"
            }
            return URL("$base/chat/completions")
        }

        val raw = workerEndpoint.trim()
        val uri = try { URI(raw) } catch (_: Exception) { null }
        require(uri != null && uri.scheme == "https" && !uri.host.isNullOrBlank() &&
            uri.userInfo == null && uri.rawQuery == null && uri.rawFragment == null) {
            "Masukkan URL HTTPS Cloudflare Worker/Workers AI yang valid di Pengaturan."
        }
        var path = (uri!!.rawPath ?: "").trimEnd('/')
        if (!path.endsWith("/chat/completions")) {
            path += if (path.endsWith("/v1")) "/chat/completions" else "/v1/chat/completions"
        }
        return URI("https", null, uri.host, uri.port, path, null, null).toURL()
    }
}
