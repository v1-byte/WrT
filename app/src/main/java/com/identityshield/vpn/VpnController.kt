package com.frostbyte.identityshield.vpn

import android.content.Context
import android.content.Intent
import android.net.VpnService

object VpnController {
    fun prepare(context: Context): Intent? = VpnService.prepare(context)
}
