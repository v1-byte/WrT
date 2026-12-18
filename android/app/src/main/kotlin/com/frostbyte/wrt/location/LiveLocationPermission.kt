package com.frostbyte.wrt.location

import android.content.Context
import android.content.Intent
import com.frostbyte.wrt.MainActivity

/**
 * Izin lokasi untuk pengukuran sinyal nyata di Engine Mapping Edge (EME).
 *
 * Posisi HP dan data sel (`TelephonyManager.getAllCellInfo`) sama-sama butuh ACCESS_FINE_LOCATION.
 * Jendela overlay tidak bisa menampilkan dialog izin, jadi izin diminta lewat [MainActivity]:
 *  - dari Flutter: metode `locationPermissionStatus` dan `requestLocationPermission`;
 *  - dari overlay: [requestIntent] membuka WRT sebentar, WRT meminta izin lalu kembali ke belakang.
 *
 * Bagian keputusan ([status], [afterRequest]) murni, tanpa API Android, supaya bisa diuji lewat JVM.
 */
object LiveLocationPermission {
    const val REQUEST_CODE = 7004

    /** Extra Intent: minta MainActivity menampilkan dialog izin lokasi. */
    const val EXTRA_REQUEST = "wrt_request_location"

    enum class State(val wire: String) {
        /** Izin lokasi presisi diberikan. Cukup untuk posisi dan data sel. */
        GRANTED("granted"),

        /** Android 12+: pengguna hanya memberi lokasi perkiraan. Data sel tidak bisa dibaca. */
        APPROXIMATE_ONLY("approximate"),

        /** Belum diberikan; dialog masih bisa ditampilkan. */
        DENIED("denied"),

        /** Ditolak dan sistem tidak mau bertanya lagi; arahkan ke pengaturan aplikasi. */
        BLOCKED("blocked"),
    }

    /**
     * Status tanpa meminta apa pun. "Belum pernah ditanya" dan "diblokir" tidak bisa dibedakan di sini,
     * jadi keduanya [State.DENIED]; [State.BLOCKED] hanya diketahui tepat setelah permintaan ([afterRequest]).
     */
    fun status(fine: Boolean, coarse: Boolean): State = when {
        fine -> State.GRANTED
        coarse -> State.APPROXIMATE_ONLY
        else -> State.DENIED
    }

    /** Hasil tepat setelah dialog: tanpa izin dan tanpa alasan tampil lagi berarti diblokir. */
    fun afterRequest(fine: Boolean, coarse: Boolean, canAskAgain: Boolean): State = when {
        fine -> State.GRANTED
        coarse -> State.APPROXIMATE_ONLY
        canAskAgain -> State.DENIED
        else -> State.BLOCKED
    }

    /** Pengukuran nyata hanya boleh jalan bila izin presisi diberikan. */
    fun canMeasure(state: State): Boolean = state == State.GRANTED

    /** Bentuk yang dikirim ke Flutter lewat MethodChannel. */
    fun toMap(state: State, fine: Boolean, coarse: Boolean): Map<String, Any> =
        mapOf("state" to state.wire, "fine" to fine, "coarse" to coarse)

    /** Intent untuk overlay: buka WRT di depan dan minta izin lokasi. */
    fun requestIntent(ctx: Context): Intent =
        Intent(ctx, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(EXTRA_REQUEST, true)
}
