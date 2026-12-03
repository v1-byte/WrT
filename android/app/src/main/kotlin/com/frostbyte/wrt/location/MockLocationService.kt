package com.frostbyte.wrt.location

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import com.frostbyte.wrt.MainActivity

/**
 * Foreground service that publishes mock GPS via test provider.
 * Device must allow mock locations / select this app as mock location app in Developer options.
 */
class MockLocationService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var locationManager: LocationManager? = null
    private var lat = 0.0
    private var lng = 0.0
    private var acc = 10f
    private var running = false

    private val tick = object : Runnable {
        override fun run() {
            if (!running) return
            try {
                val loc = Location(LocationManager.GPS_PROVIDER).apply {
                    latitude = lat
                    longitude = lng
                    accuracy = acc
                    time = System.currentTimeMillis()
                    elapsedRealtimeNanos = SystemClock.elapsedRealtimeNanos()
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        bearingAccuracyDegrees = 1f
                        speedAccuracyMetersPerSecond = 0.1f
                        verticalAccuracyMeters = 3f
                    }
                }
                locationManager?.setTestProviderLocation(LocationManager.GPS_PROVIDER, loc)
                // Also try network provider if registered
                try {
                    locationManager?.setTestProviderLocation(LocationManager.NETWORK_PROVIDER, loc)
                } catch (_: Exception) {}
                MockLocationState.setActive(this@MockLocationService, true, lat, lng, "Mock location aktif")
                handler.postDelayed(this, INTERVAL_MS)
            } catch (e: Exception) {
                MockLocationState.setActive(
                    this@MockLocationService, false, lat, lng,
                    "Gagal update: ${e.message}"
                )
                stopSelf()
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (intent == null) {
            // Dimulai ulang oleh sistem tanpa intent: pakai koordinat terakhir, jangan jatuh ke 0,0.
            val last = MockLocationState.snapshot(this)
            val la = last["lat"] as? Double
            val ln = last["lng"] as? Double
            if (last["active"] != true || la == null || ln == null) {
                stopSelf()
                return START_NOT_STICKY
            }
            lat = la
            lng = ln
        } else {
            lat = intent.getDoubleExtra(EXTRA_LAT, 0.0)
            lng = intent.getDoubleExtra(EXTRA_LNG, 0.0)
            acc = intent.getFloatExtra(EXTRA_ACC, 10f).coerceIn(1f, 5000f)
        }

        startForeground(NOTIF_ID, buildNotification("Mengaktifkan mock location…"))
        try {
            setupProvider()
            running = true
            handler.removeCallbacks(tick)
            handler.post(tick)
            MockLocationState.setActive(this, true, lat, lng, "Mock location aktif")
        } catch (e: SecurityException) {
            MockLocationState.setActive(this, false, lat, lng,
                "Izin ditolak. Pilih WRT sebagai app mock location di Opsi pengembang.")
            stopSelf()
        } catch (e: Exception) {
            MockLocationState.setActive(this, false, lat, lng, "Error: ${e.message}")
            stopSelf()
        }
        return START_STICKY
    }

    private fun setupProvider() {
        val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        locationManager = lm
        fun ensure(name: String) {
            try {
                lm.addTestProvider(
                    name, false, false, false, false,
                    true, true, true,
                    1, // POWER_USAGE_LOW
                    1  // ACCURACY_FINE
                )
            } catch (_: IllegalArgumentException) {
                // already exists
            } catch (_: Exception) {
                try {
                    @Suppress("DEPRECATION")
                    lm.addTestProvider(name, false, false, false, false, true, true, true, 1, 1)
                } catch (_: Exception) {}
            }
            try {
                lm.setTestProviderEnabled(name, true)
            } catch (_: Exception) {}
        }
        ensure(LocationManager.GPS_PROVIDER)
        try { ensure(LocationManager.NETWORK_PROVIDER) } catch (_: Exception) {}
    }

    private fun buildNotification(text: String): Notification {
        val channelId = "wrt_mock_location"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(
                NotificationChannel(channelId, "Mock Location", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val stop = PendingIntent.getService(
            this, 1,
            Intent(this, MockLocationService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return NotificationCompat.Builder(this, channelId)
            .setContentTitle("WRT Mock Location")
            .setContentText(text)
            .setSmallIcon(com.frostbyte.wrt.R.drawable.ic_stat_wrt)
            .setContentIntent(open)
            .addAction(0, "Stop", stop)
            .setOngoing(true)
            .build()
    }

    override fun onDestroy() {
        running = false
        handler.removeCallbacks(tick)
        // Hapus test provider agar lokasi asli perangkat kembali setelah Stop.
        for (p in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
            try { locationManager?.setTestProviderEnabled(p, false) } catch (_: Exception) {}
            try { locationManager?.removeTestProvider(p) } catch (_: Exception) {}
        }
        MockLocationState.setActive(this, false, lat, lng, "Mock location dimatikan")
        super.onDestroy()
    }

    companion object {
        const val ACTION_STOP = "com.frostbyte.wrt.STOP_MOCK"
        const val EXTRA_LAT = "lat"
        const val EXTRA_LNG = "lng"
        const val EXTRA_ACC = "acc"
        private const val NOTIF_ID = 4201
        private const val INTERVAL_MS = 1000L
    }
}

object MockLocationState {
    private const val PREF = "wrt_mock_loc"
    private const val K_ACTIVE = "active"
    private const val K_LAT = "lat"
    private const val K_LNG = "lng"
    private const val K_STATUS = "status"

    fun setActive(ctx: Context, active: Boolean, lat: Double, lng: Double, status: String) {
        ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE).edit()
            .putBoolean(K_ACTIVE, active)
            .putString(K_LAT, lat.toString())
            .putString(K_LNG, lng.toString())
            .putString(K_STATUS, status)
            .apply()
    }

    fun snapshot(ctx: Context): Map<String, Any?> {
        val p = ctx.getSharedPreferences(PREF, Context.MODE_PRIVATE)
        return mapOf(
            "active" to p.getBoolean(K_ACTIVE, false),
            "lat" to (p.getString(K_LAT, null)?.toDoubleOrNull()),
            "lng" to (p.getString(K_LNG, null)?.toDoubleOrNull()),
            "status" to p.getString(K_STATUS, "Belum aktif")
        )
    }
}
