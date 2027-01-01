package tz.co.ngaovpn.ngao_vpn

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import com.wireguard.android.backend.GoBackend

/** Answers Android when it starts the VPN by itself (always-on, or after a restart). */
class NgaoApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        TunnelController.init(this)
        GoBackend.setAlwaysOnCallback { TunnelController.alwaysOn(this) }
        pushChannel()
    }

    /** The channel push notifications arrive in, named in the app's language. */
    private fun pushChannel() {
        if (Build.VERSION.SDK_INT < 26) return
        val lang = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).getString("flutter.lang", "en")
        val name = if (lang == "sw") "Akaunti na habari" else "Account and news"
        val channel = NotificationChannel("news", name, NotificationManager.IMPORTANCE_DEFAULT)
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }
}
