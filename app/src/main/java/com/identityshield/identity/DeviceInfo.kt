package com.frostbyte.identityshield.identity

import android.os.Build

object DeviceInfo {
    val manufacturer: String get() = Build.MANUFACTURER.orEmpty()
    val model: String get() = Build.MODEL.orEmpty()
    val androidVersion: String get() = Build.VERSION.RELEASE.orEmpty()
}
