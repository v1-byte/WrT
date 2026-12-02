package com.frostbyte.identityshield.vpn

import android.net.VpnService
import android.content.Intent
import android.os.ParcelFileDescriptor

/**
 * Starter service only. No tunnel is established in this scaffold.
 * A production implementation must integrate a real VPN protocol and
 * correctly handle routing, DNS, IPv4/IPv6, lifecycle and leak protection.
 */
class ShieldVpnService : VpnService() {
    private var tunnel: ParcelFileDescriptor? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Intentionally does not establish a fake or incomplete tunnel.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        tunnel?.close()
        tunnel = null
        super.onDestroy()
    }
}
