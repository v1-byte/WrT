package com.frostbyte.identityshield.location

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.content.pm.ServiceInfo
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import com.frostbyte.identityshield.MainActivity

/**
 * Keeps a user-selected Android test provider active while its foreground notification is shown.
 * Android marks locations from this provider as mock/test locations.
 */
class SystemMockLocationService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var locationManager: LocationManager? = null
    private var providerRegistered = false
    private var coordinates: CustomCoordinates? = null
    private var startupOrUpdateFailed = false

    private val publishLocation = object : Runnable {
        override fun run() {
            val point = coordinates ?: return
            try {
                val location = Location(LocationManager.GPS_PROVIDER).apply {
                    latitude = point.latitude
                    longitude = point.longitude
                    accuracy = 5f
                    time = System.currentTimeMillis()
                    elapsedRealtimeNanos = SystemClock.elapsedRealtimeNanos()
                }
                locationManager?.setTestProviderLocation(LocationManager.GPS_PROVIDER, location)
                SystemLocationState.recordHeartbeat(this@SystemMockLocationService)
                handler.postDelayed(this, UPDATE_INTERVAL_MS)
            } catch (error: Exception) {
                startupOrUpdateFailed = true
                SystemLocationState.setStatus(
                    this@SystemMockLocationService,
                    false,
                    "Gagal memperbarui provider lokasi: ${error.message ?: error.javaClass.simpleName}"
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

        val prefs = getSharedPreferences(SystemLocationState.PREFS, MODE_PRIVATE)
        val lat = intent?.getDoubleExtra(EXTRA_LATITUDE, Double.NaN)
            ?.takeIf { it.isFinite() } ?: prefs.getString(SystemLocationState.KEY_LATITUDE, DEFAULT_LATITUDE.toString())!!.toDoubleOrNull()
                ?: DEFAULT_LATITUDE
        val lon = intent?.getDoubleExtra(EXTRA_LONGITUDE, Double.NaN)
            ?.takeIf { it.isFinite() } ?: prefs.getString(SystemLocationState.KEY_LONGITUDE, DEFAULT_LONGITUDE.toString())!!.toDoubleOrNull()
                ?: DEFAULT_LONGITUDE
        coordinates = runCatching { CustomCoordinates(lat, lon) }.getOrNull()
        if (coordinates == null) {
            SystemLocationState.setStatus(this, false, "Koordinat lokasi sistem tidak valid.")
            stopSelf()
            return START_NOT_STICKY
        }

        try {
            startAsForeground()
            val manager = getSystemService(LocationManager::class.java)
            locationManager = manager
            runCatching { manager.removeTestProvider(LocationManager.GPS_PROVIDER) }
            manager.addTestProvider(
                LocationManager.GPS_PROVIDER,
                false, false, false, false,
                true, true, true,
                android.location.Criteria.POWER_LOW,
                android.location.Criteria.ACCURACY_FINE
            )
            providerRegistered = true
            manager.setTestProviderEnabled(LocationManager.GPS_PROVIDER, true)
            val point = coordinates!!
            prefs.edit()
                .putString(SystemLocationState.KEY_LATITUDE, point.latitude.toString())
                .putString(SystemLocationState.KEY_LONGITUDE, point.longitude.toString())
                .apply()
            SystemLocationState.setStatus(
                this,
                true,
                "Lokasi sistem kustom aktif: ${point.latitude}, ${point.longitude}. Android menandainya sebagai mock."
            )
            handler.removeCallbacks(publishLocation)
            publishLocation.run()
            return START_STICKY
        } catch (error: SecurityException) {
            startupOrUpdateFailed = true
            SystemLocationState.setStatus(
                this,
                false,
                "Izin provider ditolak. Pilih WRT Droid di Opsi developer > Pilih aplikasi lokasi mock, lalu coba lagi."
            )
            stopSelf()
            return START_NOT_STICKY
        } catch (error: Exception) {
            startupOrUpdateFailed = true
            SystemLocationState.setStatus(
                this,
                false,
                "Provider lokasi tidak dapat diaktifkan: ${error.message ?: error.javaClass.simpleName}"
            )
            stopSelf()
            return START_NOT_STICKY
        }
    }

    private fun startAsForeground() {
        createNotificationChannel()
        val stopIntent = PendingIntent.getService(
            this,
            REQUEST_STOP,
            Intent(this, SystemMockLocationService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val openApp = PendingIntent.getActivity(
            this,
            REQUEST_OPEN,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val point = coordinates
        val notification: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setContentTitle("Lokasi sistem kustom aktif")
            .setContentText(point?.let { "${it.latitude}, ${it.longitude} · status Android: mock" } ?: "Menyiapkan provider lokasi Android")
            .setContentIntent(openApp)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Hentikan", stopIntent)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            ServiceCompat.startForeground(
                this,
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Lokasi sistem kustom",
                NotificationManager.IMPORTANCE_LOW
            ).apply { description = "Menunjukkan saat provider lokasi uji Android sedang aktif." }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    private fun removeProvider() {
        handler.removeCallbacks(publishLocation)
        if (providerRegistered) {
            runCatching { locationManager?.setTestProviderEnabled(LocationManager.GPS_PROVIDER, false) }
            runCatching { locationManager?.removeTestProvider(LocationManager.GPS_PROVIDER) }
            providerRegistered = false
        }
        coordinates = null
    }

    override fun onDestroy() {
        removeProvider()
        if (!startupOrUpdateFailed) {
            SystemLocationState.setStatus(this, false, "Lokasi sistem kustom tidak aktif.")
        } else {
            getSharedPreferences(SystemLocationState.PREFS, MODE_PRIVATE)
                .edit().putBoolean(SystemLocationState.KEY_ACTIVE, false).apply()
        }
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    companion object {
        const val ACTION_START = "com.frostbyte.identityshield.location.START"
        const val ACTION_STOP = "com.frostbyte.identityshield.location.STOP"
        const val EXTRA_LATITUDE = "latitude"
        const val EXTRA_LONGITUDE = "longitude"
        private const val CHANNEL_ID = "wrt_system_custom_location"
        private const val NOTIFICATION_ID = 7421
        private const val REQUEST_STOP = 7422
        private const val REQUEST_OPEN = 7423
        private const val UPDATE_INTERVAL_MS = 2000L
        private const val DEFAULT_LATITUDE = -6.2088
        private const val DEFAULT_LONGITUDE = 106.8456
    }
}
