package tz.co.ngaovpn.ngao_vpn

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnService
import android.os.SystemClock
import android.util.Log
import com.wireguard.android.backend.BackendException
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.BadConfigException
import com.wireguard.config.Config
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * The one WireGuard tunnel, kept by the process rather than the screen, so it
 * keeps running when the app is closed. Every change runs on one thread, in
 * the order asked, so fast taps end in the state chosen last.
 *
 * It logs states and reasons only: never a key, a token or a configuration.
 */
object TunnelController {
    enum class State { DOWN, CONNECTING, UP, RECONNECTING }

    /** Why the tunnel is down when nobody asked for that. Read by the app. */
    enum class Reason { REVOKED, STOPPED, CONFIG, PERMISSION, START, DNS, OTHER }

    private const val TAG = "NgaoTunnel"
    private const val WATCH_MS = 2_000L
    private val ADDRESS = Regex("""(?im)^\s*Address\s*=\s*([^\s,/]+)""")

    /** Bytes go out and none come back for this long: the link is lost. */
    private const val STALL_MS = 20_000L

    /** Waits between attempts to bring a lost link back. */
    private val BACKOFF_MS = longArrayOf(0, 5_000, 10_000, 20_000, 40_000, 80_000, 160_000, 300_000)

    private val worker = Executors.newSingleThreadScheduledExecutor { Thread(it, "ngao-tunnel") }
    private lateinit var app: Context
    private val backend by lazy { GoBackend(app) }
    private val store by lazy { ConfigStore(app) }

    @Volatile var state = State.DOWN; private set
    @Volatile var reason: Reason? = null; private set
    @Volatile var detail: String? = null; private set
    @Volatile var since = 0L; private set
    @Volatile var attempts = 0; private set
    @Volatile var selfExcluded = false; private set
    @Volatile var lockdown = false; private set
    @Volatile var serverId: String? = null; private set
    @Volatile var label = ""; private set
    @Volatile var lang = "en"; private set
    @Volatile private var hasNetwork = true

    private var config: String? = null
    private var expectingDown = false
    private var watch: ScheduledFuture<*>? = null
    private var lastRx = 0L

    /** Bytes from earlier tunnels in this session, as reopening restarts the counters. */
    private var baseRx = 0L
    private var baseTx = 0L
    private var lastRxAt = 0L
    private var txAtRx = 0L
    private var nextTryAt = 0L
    private var networks = mutableSetOf<Network>()
    private var callbackRegistered = false

    private val tunnel = object : Tunnel {
        override fun getName() = "ngao"
        override fun onStateChange(newState: Tunnel.State) {
            if (newState == Tunnel.State.DOWN) worker.execute { onLibraryDown() }
        }
    }

    fun init(context: Context) {
        if (!::app.isInitialized) app = context.applicationContext
    }

    // --- Called by the app and the notification ---

    /** Brings up [wgQuick] and keeps it up until [down]. */
    fun up(context: Context, wgQuick: String, serverId: String?, label: String, lang: String) {
        init(context)
        // Throws on a bad configuration, so the app can say so.
        Config.parse(wgQuick.byteInputStream())
        worker.submit {
            this.config = wgQuick
            this.serverId = serverId
            this.label = label
            this.lang = lang
            store.save(ConfigStore.Saved(wgQuick, serverId, label, lang))
            reason = null
            detail = null
            attempts = 0
            since = 0L
            start(State.CONNECTING)
        }.get()
    }

    /** The person asked to disconnect. */
    fun down(context: Context) {
        init(context)
        worker.submit { stop(null) }.get()
    }

    /** Android started the VPN by itself: always-on, or after a restart. */
    fun alwaysOn(context: Context) {
        init(context)
        worker.execute {
            if (state != State.DOWN) return@execute
            val saved = store.load()
            if (saved == null) {
                Log.i(TAG, "Always-on start with nothing saved")
                TunnelService.showOpenApp(app)
                return@execute
            }
            config = saved.config
            serverId = saved.serverId
            label = saved.label
            lang = saved.lang
            reason = null
            attempts = 0
            since = 0L
            start(State.CONNECTING)
        }
    }

    fun status(context: Context): Map<String, Any?> {
        init(context)
        return worker.submit<Map<String, Any?>> {
            var rx = 0L
            var tx = 0L
            var handshake = 0L
            if (state != State.DOWN) {
                try {
                    val s = backend.getStatistics(tunnel)
                    rx = baseRx + s.totalRx()
                    tx = baseTx + s.totalTx()
                    handshake = s.peers().maxOfOrNull { s.peer(it)?.latestHandshakeEpochMillis ?: 0L } ?: 0L
                } catch (e: Exception) {
                    // Between a down and an up: report zero.
                }
            }
            mapOf(
                "state" to state.name.lowercase(),
                "reason" to reason?.name?.lowercase(),
                "detail" to detail,
                "rx" to rx,
                "tx" to tx,
                "handshake" to handshake,
                "since" to since,
                "attempts" to attempts,
                "server_id" to serverId,
                "label" to label,
                "self_excluded" to selfExcluded,
                "lockdown" to lockdown,
                "network" to hasNetwork,
                "address" to config?.let { ADDRESS.find(it)?.groupValues?.get(1) },
            )
        }.get()
    }

    // --- On the worker thread ---

    private fun start(next: State) {
        val text = config ?: return
        if (VpnService.prepare(app) != null) {
            fail(Reason.PERMISSION, null)
            return
        }
        state = next
        TunnelService.start(app)
        watchNetworks()
        try {
            val (wgQuick, excluded) = withoutThisApp(text)
            selfExcluded = excluded
            val parsed = wgQuick.byteInputStream().use { Config.parse(it) }
            if (backend.getState(tunnel) == Tunnel.State.UP) {
                if (next == State.RECONNECTING) {
                    val s = backend.getStatistics(tunnel)
                    baseRx += s.totalRx()
                    baseTx += s.totalTx()
                }
                expectingDown = true
                backend.setState(tunnel, Tunnel.State.DOWN, null)
                expectingDown = false
            }
            if (next == State.CONNECTING) {
                baseRx = 0L
                baseTx = 0L
            }
            backend.setState(tunnel, Tunnel.State.UP, parsed)
            // Counters start again with each tunnel. While reconnecting, the
            // time of the last reply stays, so the next try follows the
            // growing waits instead of another 20 seconds of stall.
            lastRx = 0L
            txAtRx = 0L
            if (next != State.RECONNECTING) lastRxAt = SystemClock.elapsedRealtime()
            if (since == 0L) since = System.currentTimeMillis()
            startWatch()
            // Read once the service runs; earlier it isn't known. Only reported, not acted on.
            lockdown = alwaysOnLockdown()
            Log.i(TAG, "Up (${next.name.lowercase()}), self-excluded=$excluded, lockdown=$lockdown")
        } catch (e: BadConfigException) {
            // Its text can quote the configuration, so only the place is kept.
            fail(Reason.CONFIG, "${e.section.name.lowercase()}:${e.location.name.lowercase()}")
            return
        } catch (e: BackendException) {
            Log.w(TAG, "Backend: ${e.reason}")
            when (e.reason) {
                BackendException.Reason.VPN_NOT_AUTHORIZED -> fail(Reason.PERMISSION, null)
                BackendException.Reason.DNS_RESOLUTION_FAILURE -> retryLater(Reason.DNS)
                else -> retryLater(Reason.START)
            }
            return
        } catch (e: Exception) {
            Log.w(TAG, "Up failed: ${e.javaClass.simpleName}")
            retryLater(Reason.OTHER)
            return
        }
        TunnelService.update(app)
    }

    /**
     * This app's own calls (the API and response-time checks) go around the
     * tunnel, so they stay correct and reachable when the tunnel stalls. They
     * go to the same server as the tunnel itself, so nothing new is revealed.
     * Lockdown ("Block connections without VPN") doesn't block them: Android
     * exempts the VPN app itself. Tested on a Pixel 7, Android 17, after a
     * restart in lockdown. Not done when the configuration lists
     * IncludedApplications: this app is outside the tunnel then anyway.
     */
    private fun withoutThisApp(text: String): Pair<String, Boolean> {
        val lines = text.lines().toMutableList()
        val start = lines.indexOfFirst { it.trim().equals("[Interface]", ignoreCase = true) }
        if (start < 0) return text to false
        var end = lines.subList(start + 1, lines.size).indexOfFirst { it.trim().startsWith("[") }
        end = if (end < 0) lines.size else start + 1 + end
        val section = start + 1 until end
        if (section.any { lines[it].trim().startsWith("IncludedApplications", ignoreCase = true) }) return text to false
        val me = app.packageName
        val i = section.firstOrNull { lines[it].trim().startsWith("ExcludedApplications", ignoreCase = true) }
        if (i != null) {
            val apps = lines[i].substringAfter('=').split(',').map { it.trim() }.filter { it.isNotEmpty() }
            if (me !in apps) lines[i] = "ExcludedApplications = ${(apps + me).joinToString(", ")}"
        } else {
            lines.add(start + 1, "ExcludedApplications = $me")
        }
        return lines.joinToString("\n") to true
    }

    private fun alwaysOnLockdown(): Boolean = try {
        backend.isLockdownEnabled
    } catch (e: Exception) {
        false
    }

    private fun stop(why: Reason?) {
        watch?.cancel(false)
        watch = null
        if (backend.getState(tunnel) == Tunnel.State.UP) {
            expectingDown = true
            try {
                backend.setState(tunnel, Tunnel.State.DOWN, null)
            } catch (e: Exception) {
                Log.w(TAG, "Down failed: ${e.javaClass.simpleName}")
            }
            expectingDown = false
        }
        state = State.DOWN
        reason = why
        since = 0L
        attempts = 0
        baseRx = 0L
        baseTx = 0L
        TunnelService.stop(app)
        Log.i(TAG, "Down${why?.let { " ($it)" } ?: ""}")
    }

    private fun fail(why: Reason, detail: String?) {
        this.detail = detail
        stop(why)
    }

    /** The tunnel wouldn't come up. Keep trying, waiting longer each time. */
    private fun retryLater(why: Reason) {
        state = State.RECONNECTING
        reason = why
        attempts++
        val wait = BACKOFF_MS[minOf(attempts, BACKOFF_MS.size - 1)]
        nextTryAt = SystemClock.elapsedRealtime() + wait
        startWatch()
        TunnelService.update(app)
    }

    /** The library says the tunnel went down. If nobody here asked, say why. */
    private fun onLibraryDown() {
        if (expectingDown || state == State.DOWN) return
        // The library also reports the down from our own reopen. By the time
        // this runs on the worker, that reopen has finished and the tunnel is
        // up again, so it isn't an outside close. (Found on a real phone.)
        val upAgain = try {
            backend.getState(tunnel) == Tunnel.State.UP
        } catch (e: Exception) {
            false
        }
        if (upAgain) return
        val revoked = VpnService.prepare(app) != null
        Log.i(TAG, "Tunnel ended from outside, revoked=$revoked")
        stop(if (revoked) Reason.REVOKED else Reason.STOPPED)
    }

    private fun startWatch() {
        if (watch != null) return
        watch = worker.scheduleWithFixedDelay({ check() }, WATCH_MS, WATCH_MS, TimeUnit.MILLISECONDS)
    }

    private fun check() {
        try {
            if (state == State.DOWN) return
            val now = SystemClock.elapsedRealtime()
            if (state == State.RECONNECTING && backend.getState(tunnel) != Tunnel.State.UP) {
                // Waiting to try again.
                if (hasNetwork && now >= nextTryAt) start(State.RECONNECTING)
                return
            }
            if (backend.getState(tunnel) != Tunnel.State.UP) return
            val s = backend.getStatistics(tunnel)
            val rx = s.totalRx()
            val tx = s.totalTx()
            if (rx > lastRx) {
                lastRx = rx
                lastRxAt = now
                txAtRx = tx
                if (state != State.UP) {
                    state = State.UP
                    reason = null
                    attempts = 0
                    TunnelService.update(app)
                }
                return
            }
            val stalled = tx > txAtRx && now - lastRxAt > STALL_MS
            if (!stalled) return
            if (state == State.UP) {
                state = State.RECONNECTING
                nextTryAt = now
                TunnelService.update(app)
                Log.i(TAG, "Stalled")
            }
            if (hasNetwork && now >= nextTryAt) {
                // Opening it again looks the server's address up again and
                // starts a fresh handshake.
                attempts++
                nextTryAt = now + BACKOFF_MS[minOf(attempts, BACKOFF_MS.size - 1)]
                Log.i(TAG, "Trying again, attempt $attempts, next in ${(nextTryAt - now) / 1000} s")
                start(State.RECONNECTING)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Check failed: ${e.javaClass.simpleName}")
        }
    }

    /** Wi-Fi, mobile data or airplane mode: try again straight away on a new network. */
    private fun watchNetworks() {
        if (callbackRegistered) return
        val cm = app.getSystemService(ConnectivityManager::class.java) ?: return
        // A new request already leaves out VPNs, this one included.
        val request = NetworkRequest.Builder().addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build()
        cm.registerNetworkCallback(request, object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                worker.execute {
                    val fresh = networks.add(network)
                    hasNetwork = true
                    if (fresh && state == State.RECONNECTING) {
                        nextTryAt = 0L
                        attempts = 0
                    }
                    TunnelService.update(app)
                }
            }

            override fun onLost(network: Network) {
                worker.execute {
                    networks.remove(network)
                    hasNetwork = networks.isNotEmpty()
                    TunnelService.update(app)
                }
            }
        })
        callbackRegistered = true
    }

    fun openAppIntent(context: Context): Intent =
        Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
}
