package tz.co.ngaovpn.ngao_vpn

import android.app.Application
import com.wireguard.android.backend.GoBackend

/** Answers Android when it starts the VPN by itself (always-on, or after a restart). */
class NgaoApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        TunnelController.init(this)
        GoBackend.setAlwaysOnCallback { TunnelController.alwaysOn(this) }
    }
}
