package com.frostbyte.wrt

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel

/** Jembatan service -> Flutter. Kosong (null) bila UI Flutter sedang tidak hidup. */
object NativeEvents {
    @Volatile var channel: MethodChannel? = null

    /** True hanya saat MainActivity (UI WRT) sedang di depan. */
    @Volatile var appInForeground = false

    fun aiToggled(on: Boolean) {
        Handler(Looper.getMainLooper()).post {
            try {
                channel?.invokeMethod("onAiToggled", on)
            } catch (_: Exception) {
            }
        }
    }
}
