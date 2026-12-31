package tz.co.ngaovpn.ngao_vpn

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import com.wireguard.config.BadConfigException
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestPermission" -> requestPermission(result)
                "newKeys" -> background(result) {
                    val keys = KeyPair()
                    mapOf("private" to keys.privateKey.toBase64(), "public" to keys.publicKey.toBase64())
                }
                "up" -> {
                    val config = call.arguments as String
                    background(result) { NgaoTunnel.up(applicationContext, config); null }
                }
                "down" -> background(result) { NgaoTunnel.down(applicationContext); null }
                "stats" -> background(result) { NgaoTunnel.stats(applicationContext) }
                "apps" -> background(result) { launcherApps() }
                "vpnSettings" -> {
                    startActivity(Intent(Settings.ACTION_VPN_SETTINGS))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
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

    /** The library's calls can block, so they run one at a time off the main thread. */
    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: BadConfigException) {
                // The exception text can quote the configuration, so it isn't passed on.
                main.post { result.error("config", "Invalid configuration", null) }
            } catch (e: Exception) {
                main.post { result.error("tunnel", e.javaClass.simpleName, null) }
            }
        }
    }

    private companion object {
        const val CHANNEL = "tz.co.ngaovpn/tunnel"
        const val PERMISSION_REQUEST = 4711
        val worker = Executors.newSingleThreadExecutor()
    }
}
