package tz.co.ngaovpn.ngao_vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log

/**
 * Keeps the VPN running with the screen off or the app swiped away, and shows
 * the ongoing notification with the server, the status and Disconnect.
 * Android lists VPN apps under the systemExempted foreground service type.
 */
class TunnelService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        TunnelController.init(this)
        if (intent?.action == ACTION_DISCONNECT) {
            Thread { TunnelController.down(this) }.start()
            return START_NOT_STICKY
        }
        try {
            val notification = build(this)
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SYSTEM_EXEMPTED)
            } else {
                startForeground(ID, notification)
            }
        } catch (e: Exception) {
            // The tunnel still runs; only the notification and the keep-alive are missing.
            Log.w("NgaoTunnel", "Foreground start refused: ${e.javaClass.simpleName}")
        }
        // Android restarts the VPN itself through always-on, not through this.
        return START_NOT_STICKY
    }

    companion object {
        private const val ID = 1
        private const val CHANNEL = "vpn"
        private const val ACTION_DISCONNECT = "tz.co.ngaovpn.DISCONNECT"

        fun start(context: Context) {
            val intent = Intent(context, TunnelService::class.java)
            try {
                if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
            } catch (e: Exception) {
                Log.w("NgaoTunnel", "Service start refused: ${e.javaClass.simpleName}")
            }
        }

        fun update(context: Context) {
            if (TunnelController.state == TunnelController.State.DOWN) return
            manager(context).notify(ID, build(context))
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, TunnelService::class.java))
            manager(context).cancel(ID)
        }

        /** Always-on started the VPN but nothing is saved to connect with. */
        fun showOpenApp(context: Context) {
            channel(context)
            val text = words(TunnelController.lang)
            manager(context).notify(ID + 1, builder(context)
                .setContentTitle("NgaoVPN")
                .setContentText(text.openApp)
                .setContentIntent(openApp(context))
                .setAutoCancel(true)
                .build())
        }

        private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

        private fun channel(context: Context) {
            if (Build.VERSION.SDK_INT < 26) return
            val w = words(TunnelController.lang)
            val ch = NotificationChannel(CHANNEL, w.channel, NotificationManager.IMPORTANCE_LOW)
            ch.setShowBadge(false)
            manager(context).createNotificationChannel(ch)
        }

        @Suppress("DEPRECATION")
        private fun builder(context: Context): Notification.Builder =
            if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL) else Notification.Builder(context)

        private fun openApp(context: Context): PendingIntent = PendingIntent.getActivity(
            context, 0, TunnelController.openAppIntent(context),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

        fun build(context: Context): Notification {
            channel(context)
            val c = TunnelController
            val w = words(c.lang)
            val status = when (c.state) {
                TunnelController.State.UP -> w.connected
                TunnelController.State.CONNECTING -> w.connecting
                TunnelController.State.RECONNECTING -> w.reconnecting
                TunnelController.State.DOWN -> w.disconnected
            }
            val disconnect = PendingIntent.getService(
                context, 1, Intent(context, TunnelService::class.java).setAction(ACTION_DISCONNECT),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            val b = builder(context)
                .setSmallIcon(R.drawable.ic_stat_shield)
                .setContentTitle(if (c.label.isEmpty()) "NgaoVPN" else c.label)
                .setContentText(status)
                .setContentIntent(openApp(context))
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setShowWhen(c.since > 0)
                .setWhen(if (c.since > 0) c.since else System.currentTimeMillis())
                .setUsesChronometer(c.state == TunnelController.State.UP && c.since > 0)
                .addAction(Notification.Action.Builder(null, w.disconnect, disconnect).build())
            if (Build.VERSION.SDK_INT >= 31) b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            return b.build()
        }

        private class Words(
            val channel: String, val connected: String, val connecting: String, val reconnecting: String,
            val disconnected: String, val disconnect: String, val openApp: String,
        )

        private fun words(lang: String) = if (lang == "sw") Words(
            channel = "Hali ya VPN",
            connected = "Umeunganishwa",
            connecting = "Inaunganisha…",
            reconnecting = "Inaunganisha tena…",
            disconnected = "Hujaunganishwa",
            disconnect = "Katisha",
            openApp = "Fungua NgaoVPN ili kuunganisha.",
        ) else Words(
            channel = "VPN status",
            connected = "Connected",
            connecting = "Connecting…",
            reconnecting = "Reconnecting…",
            disconnected = "Disconnected",
            disconnect = "Disconnect",
            openApp = "Open NgaoVPN to connect.",
        )
    }
}
