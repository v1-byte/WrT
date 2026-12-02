package com.frostbyte.identityshield

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import com.frostbyte.identityshield.browser.PrivateBrowser
import com.frostbyte.identityshield.core.WebUrlPolicy

/** Receives a web link explicitly opened/shared to Identity Shield and routes it to its own WebView. */
class IncomingLinkActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val sharedUrl = intent?.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
            ?.let { Regex("https?://[^\\s]+", RegexOption.IGNORE_CASE).find(it)?.value }
            ?.trimEnd('.', ',', ')', ']', '}', '"', '\'')
        val uri: Uri? = intent?.data ?: sharedUrl?.let(Uri::parse)
        val safeUrl = uri?.let { WebUrlPolicy.normalize(it.toString()) }
        if (safeUrl != null) {
            startActivity(Intent(this, PrivateBrowser::class.java).putExtra("url", safeUrl))
        }
        finish()
    }
}
