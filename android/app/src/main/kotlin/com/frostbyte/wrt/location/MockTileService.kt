package com.frostbyte.wrt.location

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import com.frostbyte.wrt.MainActivity

/**
 * Quick Settings Tile "Lokasi on/off".
 * Aktif -> kirim STOP. Mati -> mulai lagi di titik terakhir; bila belum ada
 * titik (atau sistem menolak memulai layanan dari tile), buka aplikasi.
 */
@RequiresApi(Build.VERSION_CODES.N)
class MockTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        render()
    }

    override fun onClick() {
        super.onClick()
        val snap = MockLocationState.snapshot(this)
        if (snap["active"] == true) {
            startService(
                Intent(this, MockLocationService::class.java)
                    .setAction(MockLocationService.ACTION_STOP)
            )
            return
        }
        val last = MockLocationState.lastPoint(this)
        if (last == null || snap["appSelected"] != true) {
            openApp()
            return
        }
        try {
            val i = Intent(this, MockLocationService::class.java)
                .putExtra(MockLocationService.EXTRA_LAT, last.first)
                .putExtra(MockLocationService.EXTRA_LNG, last.second)
                .putExtra(MockLocationService.EXTRA_ACC, last.third)
            ContextCompat.startForegroundService(this, i)
        } catch (_: Exception) {
            openApp()
        }
    }

    private fun openApp() {
        val i = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= 34) {
            val pi = PendingIntent.getActivity(
                this, 0, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            startActivityAndCollapse(pi)
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(i)
        }
    }

    private fun render() {
        val tile = qsTile ?: return
        val snap = MockLocationState.snapshot(this)
        val active = snap["active"] == true
        tile.state = if (active) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = "Lokasi WRT"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = if (active) "Aktif" else "Mati"
        }
        tile.icon = Icon.createWithResource(this, com.frostbyte.wrt.R.drawable.ic_stat_wrt)
        tile.updateTile()
    }

    companion object {
        /** Minta sistem memperbarui tampilan tile (dipanggil saat status mock berubah). */
        fun refresh(ctx: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
            try {
                requestListeningState(ctx, ComponentName(ctx, MockTileService::class.java))
            } catch (_: Exception) {
            }
        }
    }
}
