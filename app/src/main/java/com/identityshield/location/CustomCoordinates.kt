package com.frostbyte.identityshield.location

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import androidx.core.content.ContextCompat

/** User-selected coordinate pair for Android's test location provider. */
data class CustomCoordinates(val latitude: Double, val longitude: Double) {
    init {
        require(latitude.isFinite() && latitude in -90.0..90.0) { "Latitude must be between -90 and 90." }
        require(longitude.isFinite() && longitude in -180.0..180.0) { "Longitude must be between -180 and 180." }
    }

    companion object {
        fun parse(latitude: String, longitude: String): CustomCoordinates? {
            val lat = latitude.trim().toDoubleOrNull() ?: return null
            val lon = longitude.trim().toDoubleOrNull() ?: return null
            if (!lat.isFinite() || lat !in -90.0..90.0) return null
            if (!lon.isFinite() || lon !in -180.0..180.0) return null
            return CustomCoordinates(lat, lon)
        }
    }
}

/** Shared app state for the user-started Android test provider. */
object SystemLocationState {
    const val PREFS = "wrt_system_location"
    const val KEY_ACTIVE = "active"
    const val KEY_LATITUDE = "latitude"
    const val KEY_LONGITUDE = "longitude"
    const val KEY_STATUS = "status"
    const val KEY_LAST_HEARTBEAT = "last_heartbeat"
    const val ACTION_STATE_CHANGED = "com.frostbyte.identityshield.SYSTEM_LOCATION_STATE_CHANGED"

    fun isActive(context: Context): Boolean =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE).let { prefs ->
            val lastHeartbeat = prefs.getLong(KEY_LAST_HEARTBEAT, 0L)
            prefs.getBoolean(KEY_ACTIVE, false) && lastHeartbeat > 0L &&
                System.currentTimeMillis() - lastHeartbeat in 0L..HEARTBEAT_TIMEOUT_MS
        }

    fun recordHeartbeat(context: Context) {
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putLong(KEY_LAST_HEARTBEAT, System.currentTimeMillis()).apply()
    }

    fun canShareWithWrtWebView(context: Context): Boolean {
        val hasLocationPermission = ContextCompat.checkSelfPermission(
            context, Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED || ContextCompat.checkSelfPermission(
            context, Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        return isActive(context) && hasLocationPermission
    }

    fun setStatus(context: Context, active: Boolean, status: String) {
        val editor = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean(KEY_ACTIVE, active)
            .putString(KEY_STATUS, status)
        if (!active) editor.remove(KEY_LAST_HEARTBEAT)
        editor.apply()
        context.applicationContext.sendBroadcast(
            android.content.Intent(ACTION_STATE_CHANGED).setPackage(context.packageName)
        )
    }

    private const val HEARTBEAT_TIMEOUT_MS = 10_000L
}
