package dev.yamabiko.core

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * The MethodChannel bridge to the Go core bound with gomobile, plus the little
 * that starts and stops the system VPN on the phone side.
 *
 * The core (`mobile.Mobile`, lower-cased by the binder) is a SOCKS5/HTTP proxy;
 * [startVpn] raises the Android tunnel that feeds it, [stopVpn] lowers it.
 */
class YamabikoCorePlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {
    private var channel: MethodChannel? = null
    private var appContext: Context? = null
    private var activity: Activity? = null
    private val main = Handler(Looper.getMainLooper())

    @Volatile private var vpnRunning = false
    private var pendingVpn: MethodChannel.Result? = null
    private var pendingSocks: String = DEFAULT_SOCKS
    private var pendingRule: Boolean = true

    private val activityListener = PluginRegistry.ActivityResultListener { requestCode, resultCode, intent ->
        if (requestCode == REQ_VPN) {
            val res = pendingVpn
            pendingVpn = null
            if (res != null) {
                main.post {
                    if (resultCode == Activity.RESULT_OK) {
                        launchVpnService()
                        res.success(true)
                    } else {
                        res.success(false)
                    }
                }
            }
            true
        } else {
            false
        }
    }

    // ---- engine ----

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
        try {
            appContext?.filesDir?.absolutePath?.let { mobile.Mobile.setDataDir(it) }
        } catch (_: Throwable) {
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        appContext = null
    }

    // ---- activity (for the VPN permission prompt) ----

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        binding.addActivityResultListener(activityListener)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
        binding.addActivityResultListener(activityListener)
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    // ---- method dispatch ----

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                val config = call.arguments as? String ?: ""
                // start() blocks until the tunnel is up (<= ~20s): run it off the
                // platform thread and answer on the main thread.
                Thread {
                    val err = try {
                        mobile.Mobile.start(config)
                        null
                    } catch (t: Throwable) {
                        t.message ?: t.toString()
                    }
                    post(result, err)
                }.start()
            }
            "stop" -> background(result) { mobile.Mobile.stop() }
            "running" -> result.success(mobile.Mobile.running())
            "listening" -> result.success(mobile.Mobile.listening())
            "lastError" -> result.success(mobile.Mobile.lastError())
            "logs" -> result.success(mobile.Mobile.logs())
            "version" -> result.success(mobile.Mobile.version())
            "startVpn" -> startVpn(call, result)
            "stopVpn" -> {
                stopVpnService()
                result.success(true)
            }
            "vpnActive" -> result.success(vpnRunning)
            "chnrouteInfo" -> result.success(mobile.Mobile.chnrouteInfo())
            "updateChnroute" -> background(result) { mobile.Mobile.updateChnroute() }
            else -> result.notImplemented()
        }
    }

    private fun startVpn(call: MethodCall, result: MethodChannel.Result) {
        // args: {socks: "host:port", rule: true|false}
        val args = call.arguments as? Map<*, *>
        val socks = args?.get("socks") as? String
        if (!socks.isNullOrEmpty()) pendingSocks = socks
        if (args?.get("rule") is Boolean) pendingRule = args["rule"] as Boolean
        val ctx = appContext
        if (ctx == null) {
            result.error("core", "no application context", null)
            return
        }
        val prepare = try {
            VpnService.prepare(ctx)
        } catch (t: Throwable) {
            result.error("core", t.message ?: t.toString(), null)
            return
        }
        if (prepare == null) {
            // already granted
            launchVpnService()
            result.success(true)
            return
        }
        val act = activity
        if (act == null) {
            result.error("core", "no activity to ask for the VPN permission", null)
            return
        }
        pendingVpn = result
        act.startActivityForResult(prepare, REQ_VPN)
    }

    private fun launchVpnService() {
        val ctx = appContext ?: return
        val i = Intent().setClassName(ctx.packageName, "${ctx.packageName}.YamabikoVpnService")
        i.putExtra(EXTRA_SOCKS, pendingSocks)
        i.putExtra(EXTRA_RULE, pendingRule)
        ctx.startService(i)
        vpnRunning = true
    }

    private fun stopVpnService() {
        val ctx = appContext ?: return
        ctx.stopService(Intent().setClassName(ctx.packageName, "${ctx.packageName}.YamabikoVpnService"))
        vpnRunning = false
    }

    // ---- helpers ----

    private fun post(result: MethodChannel.Result, err: String?) {
        main.post {
            if (err == null) result.success(null) else result.error("core", err, null)
        }
    }

    private inline fun background(result: MethodChannel.Result, crossinline body: () -> Unit) {
        Thread {
            val err = try {
                body()
                null
            } catch (t: Throwable) {
                t.message ?: t.toString()
            }
            post(result, err)
        }.start()
    }

    companion object {
        private const val CHANNEL = "yamabiko_core"
        private const val REQ_VPN = 0x7011
        private const val EXTRA_SOCKS = "socks"
        private const val EXTRA_RULE = "rule"
        private const val DEFAULT_SOCKS = "127.0.0.1:31980"
    }
}