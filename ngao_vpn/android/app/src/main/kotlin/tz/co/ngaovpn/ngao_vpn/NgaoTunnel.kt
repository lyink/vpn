package tz.co.ngaovpn.ngao_vpn

import android.content.Context
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.Config

/**
 * The one WireGuard tunnel. It belongs to the process, not to the activity, so
 * that turning the screen or reopening the app doesn't lose it.
 */
object NgaoTunnel {
    private var backend: GoBackend? = null

    private val tunnel = object : Tunnel {
        override fun getName() = "ngao"
        override fun onStateChange(newState: Tunnel.State) = Unit
    }

    private fun backend(context: Context): GoBackend =
        backend ?: GoBackend(context.applicationContext).also { backend = it }

    fun up(context: Context, wgQuick: String) {
        val config = wgQuick.byteInputStream().use { Config.parse(it) }
        backend(context).setState(tunnel, Tunnel.State.UP, config)
    }

    fun down(context: Context) {
        backend(context).setState(tunnel, Tunnel.State.DOWN, null)
    }

    fun stats(context: Context): Map<String, Any> {
        val b = backend(context)
        if (b.getState(tunnel) != Tunnel.State.UP) return mapOf("up" to false, "rx" to 0L, "tx" to 0L)
        val s = b.getStatistics(tunnel)
        return mapOf("up" to true, "rx" to s.totalRx(), "tx" to s.totalTx())
    }
}
