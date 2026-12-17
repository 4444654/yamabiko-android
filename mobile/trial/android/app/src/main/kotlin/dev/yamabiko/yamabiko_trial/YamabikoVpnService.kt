package dev.yamabiko.yamabiko_trial

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import hev.htproxy.TProxyService
import java.io.File
import java.net.InetSocketAddress
import java.net.Socket

/**
 * The system VPN.
 *
 * A TUN is raised with the public IPv4 ranges and all of IPv6 routed into it;
 * its file descriptor goes to hev-socks5-tunnel (the tun2socks TsuXray also
 * ships, v2.21.0), which turns every TCP/UDP flow into SOCKS5. That SOCKS5
 * endpoint is the Go router in mobile/router.go on 127.0.0.1:31981: it hands
 * the flow to the core's SOCKS5 proxy (127.0.0.1:31980 → tunnel) and, in rule
 * mode, dials mainland-China destinations out of the phone directly.
 *
 * The application is excluded from the VPN (addDisallowedApplication): the
 * core's own sockets to the exit — and the router's direct dials — leave the
 * phone on its ordinary network instead of looping back into the interface
 * they feed.
 */
class YamabikoVpnService : VpnService() {
    private var tun: ParcelFileDescriptor? = null

    @Volatile private var running = false

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.getBooleanExtra("stop", false) == true) {
            Log.i(TAG, "stop requested")
            abortStart()
            return START_NOT_STICKY
        }
        if (running) return START_STICKY
        Log.i(TAG, "onStartCommand")
        // Android 8+ shuts a VPN app down once it leaves the foreground
        // unless the service promotes itself to a foreground service (from
        // Android 14 with a declared type: specialUse, subtype vpn).
        goForeground()
        // The previous session's native teardown may still be finishing; it
        // must not stop the router this session is about to start.
        try {
            teardown?.join(3000)
        } catch (_: InterruptedException) {
        }
        val socks = intent?.getStringExtra(EXTRA_SOCKS) ?: "127.0.0.1:31980"
        val rule = intent?.getBooleanExtra(EXTRA_RULE, true) ?: true

        val pfd = try {
            Builder()
                .setSession("Yamabiko")
                .setMtu(MTU)
                .addAddress(TUN_V4, 30)
                .addAddress(TUN_V6, 128)
                .apply {
                    for (r in PUBLIC_ROUTES) {
                        val i = r.indexOf('/')
                        addRoute(r.substring(0, i), r.substring(i + 1).toInt())
                    }
                }
                .addRoute("::", 0)
                .addDnsServer(DNS)
                .addDisallowedApplication(packageName)
                .establish()
        } catch (_: Throwable) {
            null
        }
        Log.i(TAG, "start: socks=$socks rule=$rule pfd=$pfd")
        if (pfd == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        tun = pfd
        running = true
        // Same process as the plugin: tells "our VPN is up" apart from any
        // other app's VPN (getOwnerUid is cleared without location permission).
        System.setProperty("yamabiko.vpn.ours", "1")

        // The Go router first: hev-socks5-tunnel dials its endpoint right away.
        Thread({
            try {
                mobile.Mobile.startRouter(ROUTER, socks, rule)
            } catch (_: Throwable) {
            }
        }, "yamabiko-router").start()
        val up = waitPort(ROUTER_PORT)
        Log.i(TAG, "router up=$up")
        if (!up) {
            Log.w(TAG, "router never accepted: abort")
            abortStart()
            return START_NOT_STICKY
        }

        val yml = File(filesDir, "hev.yml")
        val started = try {
            yml.writeText(hevConfig())
            val r = TProxyService.TProxyStartService(yml.absolutePath, pfd.fd)
            Log.i(TAG, "hev yml=${yml.absolutePath} exist=${yml.exists()} len=${yml.length()} start=$r")
            r
        } catch (t: Throwable) {
            Log.w(TAG, "hev start failed", t)
            false
        }
        if (!started) {
            Log.w(TAG, "hev start failed: abort")
            abortStart()
        }
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        Log.i(TAG, "onDestroy")
        System.setProperty("yamabiko.vpn.ours", "0")
        // The router stops here: closing its listener ends it at once.
        try {
            mobile.Mobile.stopRouter()
        } catch (_: Throwable) {
        }
        // Let the system drop the interface first, so a dial made right
        // after cannot loop into a tunnel that is on its way out.
        super.onDestroy()
        val dead = tun
        tun = null
        // The hev stop joins its tunnel thread and can wait on live sockets:
        // it must not sit in the system's teardown path, or the interface
        // stays up and the next handshake takes the TUN's own address.
        val t = Thread({
            try {
                TProxyService.TProxyStopService()
            } catch (_: Throwable) {
            }
            try {
                dead?.close()
            } catch (_: Throwable) {
            }
        }, "yamabiko-vpn-teardown")
        teardown = t
        t.start()
    }

    private fun hevConfig(): String =
        """
        tunnel:
          mtu: $MTU
          ipv4: $TUN_V4
          ipv6: '$TUN_V6'
          icmp: 'reply'
        socks5:
          port: $ROUTER_PORT
          address: 127.0.0.1
          udp: 'udp'
        misc:
          log-level: warn
        """.trimIndent()

    /** A quick probe: true once something accepts connections on port.
     *  Runs on its own thread: a socket connect on the main thread throws
     *  NetworkOnMainThreadException and would silently report "not up". */
    private fun waitPort(port: Int): Boolean {
        var ok = false
        val t = Thread({
            for (i in 0 until 30) {
                try {
                    Socket().use { s ->
                        s.connect(InetSocketAddress("127.0.0.1", port), 200)
                    }
                    ok = true
                    return@Thread
                } catch (_: Throwable) {
                    try {
                        Thread.sleep(100)
                    } catch (_: Throwable) {
                    }
                }
            }
        }, "yamabiko-port-probe")
        t.start()
        try {
            t.join(4000)
        } catch (_: Throwable) {
        }
        return ok
    }

    /** Undo a half-started tunnel: the VPN is still bound to this service
     *  after stopSelf(), so the interface only goes away when its fd does. */
    private fun abortStart() {
        running = false
        System.setProperty("yamabiko.vpn.ours", "0")
        try {
            mobile.Mobile.stopRouter()
        } catch (_: Throwable) {
        }
        val dead = tun
        tun = null
        // hev's stop joins its tunnel thread and can wait on live sockets:
        // never run it inline on the main thread.
        val t = Thread({
            try {
                TProxyService.TProxyStopService()
            } catch (_: Throwable) {
            }
            try {
                dead?.close()
            } catch (_: Throwable) {
            }
        }, "yamabiko-abort")
        teardown = t
        t.start()
        // A foreground service stays alive through stopSelf() alone: drop the
        // notification state first or AMS never destroys it.
        try {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } catch (_: Throwable) {
        }
        stopSelf()
        try {
            t.join(1500)
        } catch (_: Throwable) {
        }
    }

    /** Promotes the service so the tunnel survives the app being put away. */
    private fun goForeground() {
        try {
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                val nm = getSystemService(NotificationManager::class.java)
                if (nm.getNotificationChannel(CHANNEL) == null) {
                    nm.createNotificationChannel(
                        NotificationChannel(
                            CHANNEL,
                            "Yamabiko",
                            NotificationManager.IMPORTANCE_LOW,
                        ),
                    )
                }
                Notification.Builder(this, CHANNEL)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
            }
            val open = PendingIntent.getActivity(
                this,
                0,
                Intent(this, MainActivity::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val n = builder
                .setSmallIcon(android.R.drawable.ic_lock_lock)
                .setContentTitle("Yamabiko")
                .setContentText("隧道运行中")
                .setContentIntent(open)
                .setOngoing(true)
                .build()
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
            } else {
                startForeground(NOTIF_ID, n)
            }
        } catch (_: Throwable) {
        }
    }

    companion object {
        @Volatile private var teardown: Thread? = null
        private const val TAG = "YamabikoVpn"
        private const val CHANNEL = "yamabiko_vpn"
        private const val NOTIF_ID = 31980
        private const val EXTRA_SOCKS = "socks"
        private const val EXTRA_RULE = "rule"
        private const val TUN_V4 = "172.19.0.1"
        private const val TUN_V6 = "fd00::2"
        private const val MTU = 1500
        private const val DNS = "1.1.1.1"
        private const val ROUTER = "127.0.0.1:31981"
        private const val ROUTER_PORT = 31981

        /** Public IPv4 space (LAN / private / reserved ranges stay direct). */
        private val PUBLIC_ROUTES: List<String> = listOf(
            "1.0.0.0/8", "2.0.0.0/7", "4.0.0.0/6", "8.0.0.0/7", "11.0.0.0/8", "12.0.0.0/6",
            "16.0.0.0/4", "32.0.0.0/3", "64.0.0.0/3", "96.0.0.0/6", "100.0.0.0/10", "100.128.0.0/9",
            "101.0.0.0/8", "102.0.0.0/7", "104.0.0.0/5", "112.0.0.0/5", "120.0.0.0/6", "124.0.0.0/7",
            "126.0.0.0/8", "128.0.0.0/3", "160.0.0.0/5", "168.0.0.0/8", "169.0.0.0/9", "169.128.0.0/10",
            "169.192.0.0/11", "169.224.0.0/12", "169.240.0.0/13", "169.248.0.0/14", "169.252.0.0/15", "169.255.0.0/16",
            "170.0.0.0/7", "172.0.0.0/12", "172.32.0.0/11", "172.64.0.0/10", "172.128.0.0/9", "173.0.0.0/8",
            "174.0.0.0/7", "176.0.0.0/4", "192.0.1.0/24", "192.0.3.0/24", "192.0.4.0/22", "192.0.8.0/21",
            "192.0.16.0/20", "192.0.32.0/19", "192.0.64.0/18", "192.0.128.0/17", "192.1.0.0/16", "192.2.0.0/15",
            "192.4.0.0/14", "192.8.0.0/13", "192.16.0.0/12", "192.32.0.0/11", "192.64.0.0/10", "192.128.0.0/11",
            "192.160.0.0/13", "192.169.0.0/16", "192.170.0.0/15", "192.172.0.0/14", "192.176.0.0/12", "192.192.0.0/10",
            "193.0.0.0/8", "194.0.0.0/7", "196.0.0.0/7", "198.0.0.0/12", "198.16.0.0/15", "198.20.0.0/14",
            "198.24.0.0/13", "198.32.0.0/12", "198.48.0.0/15", "198.50.0.0/16", "198.51.0.0/18", "198.51.64.0/19",
            "198.51.96.0/22", "198.51.101.0/24", "198.51.102.0/23", "198.51.104.0/21", "198.51.112.0/20", "198.51.128.0/17",
            "198.52.0.0/14", "198.56.0.0/13", "198.64.0.0/10", "198.128.0.0/9", "199.0.0.0/8", "200.0.0.0/7",
            "202.0.0.0/8", "203.0.0.0/18", "203.0.64.0/19", "203.0.96.0/20", "203.0.112.0/24", "203.0.114.0/23",
            "203.0.116.0/22", "203.0.120.0/21", "203.0.128.0/17", "203.1.0.0/16", "203.2.0.0/15", "203.4.0.0/14",
            "203.8.0.0/13", "203.16.0.0/12", "203.32.0.0/11", "203.64.0.0/10", "203.128.0.0/9", "204.0.0.0/6",
            "208.0.0.0/4",
        )
    }
}
