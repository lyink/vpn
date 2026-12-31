package tz.co.ngaovpn.ngao_vpn

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import com.wireguard.config.BadConfigException
import com.wireguard.config.Config
import com.wireguard.crypto.KeyPair
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** Answers the calls that lib/vpn/vpn_engine.dart makes. */
class MainActivity : FlutterActivity() {
    private val main = Handler(Looper.getMainLooper())
    private var pendingPermission: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        TunnelController.init(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestPermission" -> requestPermission(result)
                "requestNotifications" -> {
                    requestNotifications()
                    result.success(null)
                }
                "newKeys" -> background(result) {
                    val keys = KeyPair()
                    mapOf("private" to keys.privateKey.toBase64(), "public" to keys.publicKey.toBase64())
                }
                "up" -> {
                    val args = call.arguments as Map<*, *>
                    background(result) {
                        TunnelController.up(
                            applicationContext,
                            args["config"] as String,
                            args["server_id"] as String?,
                            args["label"] as String? ?: "",
                            args["lang"] as String? ?: "en",
                        )
                        null
                    }
                }
                "down" -> background(result) { TunnelController.down(applicationContext); null }
                "status" -> background(result) { TunnelController.status(applicationContext) }
                "validate" -> background(result) { validate(call.arguments as String) }
                "apps" -> background(result) { launcherApps() }
                "vpnSettings" -> {
                    startActivity(Intent(Settings.ACTION_VPN_SETTINGS))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /**
     * Null when the configuration is usable, otherwise where the problem is,
     * such as "peer:endpoint". Never the exception text, which can quote keys.
     */
    private fun validate(text: String): String? = try {
        text.byteInputStream().use { Config.parse(it) }
        null
    } catch (e: BadConfigException) {
        "${e.section.name.lowercase()}:${e.location.name.lowercase()}"
    } catch (e: Exception) {
        "config:unknown"
    }

    private fun requestPermission(result: MethodChannel.Result) {
        val question: Intent? = VpnService.prepare(this)
        if (question == null) {
            result.success(true)
            return
        }
        pendingPermission?.success(false)
        pendingPermission = result
        @Suppress("DEPRECATION")
        startActivityForResult(question, PERMISSION_REQUEST)
    }

    /** Android 13 and later hide the ongoing notification until this is allowed. */
    private fun requestNotifications() {
        if (Build.VERSION.SDK_INT < 33) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATION_REQUEST)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == PERMISSION_REQUEST) {
            pendingPermission?.success(resultCode == Activity.RESULT_OK)
            pendingPermission = null
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun launcherApps(): List<Map<String, String>> {
        val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        return packageManager.queryIntentActivities(launcher, 0)
            .filter { it.activityInfo.packageName != packageName }
            .distinctBy { it.activityInfo.packageName }
            .map { mapOf("id" to it.activityInfo.packageName, "name" to it.loadLabel(packageManager).toString()) }
            .sortedBy { it.getValue("name").lowercase() }
    }

    /** Tunnel calls can block, so they run off the main thread. */
    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: BadConfigException) {
                // The exception text can quote the configuration, so only the place is passed on.
                main.post { result.error("config", "${e.section.name.lowercase()}:${e.location.name.lowercase()}", null) }
            } catch (e: Exception) {
                main.post { result.error("tunnel", e.javaClass.simpleName, null) }
            }
        }
    }

    private companion object {
        const val CHANNEL = "tz.co.ngaovpn/tunnel"
        const val PERMISSION_REQUEST = 4711
        const val NOTIFICATION_REQUEST = 4712

        // Several at once, so a status read doesn't wait behind a slow connect.
        // TunnelController itself runs every change one at a time.
        val worker = Executors.newCachedThreadPool()
    }
}
