package dev.yamabiko.yamabiko_trial

import android.content.Intent
import android.net.VpnService
import android.os.ParcelFileDescriptor

/**
 * The tunnel that puts the phone's traffic through the core.
 *
 * A TUN interface is raised with the whole IPv4 table routed into it; its
 * packets go to the Go data plane ([mobile.Mobile.startTun]), which terminates
 * them in a gVisor stack and dials every flow through the core's local SOCKS5
 * proxy — that is the same proxy mode the trial app on iOS runs. The
 * application itself is excluded from the VPN (addDisallowedApplication): the
 * core's own sockets to the exit leave the phone directly, so they are not
 * routed back into the interface they feed.
 */
class YamabikoVpnService : VpnService() {
    private var tun: ParcelFileDescriptor? = null

    @Volatile private var running = false

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (running) return START_STICKY
        val socks = intent?.getStringExtra(EXTRA_SOCKS) ?: "127.0.0.1:1080"
        val rule = intent?.getBooleanExtra(EXTRA_RULE, true) ?: true
        val pfd = try {
            Builder()
                .setSession("Yamabiko")
                .addAddress(TUN_ADDR, 32)
                .addRoute("0.0.0.0", 0)
                .addDnsServer(DNS)
                .setMtu(MTU)
                .addDisallowedApplication(packageName)
                .establish()
        } catch (_: Throwable) {
            null
        }
        if (pfd == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        tun = pfd
        running = true
        Thread({
            try {
                mobile.Mobile.startTun(pfd.fd.toLong(), socks, MTU.toLong(), rule)
            } catch (_: Throwable) {
            }
            stopSelf()
        }, "yamabiko-tunnel").start()
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        try {
            mobile.Mobile.stopTun()
        } catch (_: Throwable) {
        }
        try {
            tun?.close()
        } catch (_: Throwable) {
        }
        tun = null
        super.onDestroy()
    }

    companion object {
        private const val EXTRA_SOCKS = "socks"
        private const val EXTRA_RULE = "rule"
        private const val TUN_ADDR = "10.9.0.2"
        private const val DNS = "1.1.1.1"
        private const val MTU = 1380
    }
}
