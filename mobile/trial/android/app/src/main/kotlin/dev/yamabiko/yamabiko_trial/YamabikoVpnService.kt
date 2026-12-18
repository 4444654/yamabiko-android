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
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.channels.ClosedByInterruptException
import java.nio.channels.FileChannel

/**
 * The system VPN, in the core's own adapter mode (yamabiko.RunTunnel).
 *
 * The system owns the adapter: what the applications send into it is read
 * here and handed to the Go core (`mobile.Mobile.inputPacket`), and every
 * packet the core gives back (`mobile.PacketFlow.writePacket`) is written
 * into the adapter. The tunnel, the names desk, the streams and the lanes
 * are all the core's — there is no tun2socks and no SOCKS hop in between.
 *
 * The core says once what the adapter is to have (address, prefix, MTU,
 * resolvers, IPv6): [mobile.Mobile.startTunnel] returns it before the adapter
 * is raised. The configuration asks `route.split = "client"`, so every
 * packet comes in and the core sends the direct (mainland-China) ones out
 * itself through its own stack — the application is excluded from the VPN
 * (addDisallowedApplication), so its sockets leave on the ordinary network.
 */
class YamabikoVpnService : VpnService() {
    private var tun: ParcelFileDescriptor? = null
    private var out: FileOutputStream? = null

    @Volatile private var running = false
    @Volatile private var starting = false
    @Volatile private var stopping = false

    private var reader: Thread? = null
    private val writeLock = Any()

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.getBooleanExtra(EXTRA_STOP, false) == true) {
            Log.i(TAG, "stop requested")
            stopping = true
            tearDown()
            try {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } catch (_: Throwable) {
            }
            stopSelf()
            return START_NOT_STICKY
        }
        if (running || starting) return START_STICKY
        val config = intent?.getStringExtra(EXTRA_CONFIG) ?: ""
        if (config.isEmpty()) {
            stopSelf()
            return START_NOT_STICKY
        }
        starting = true
        stopping = false
        // Android 8+ shuts a VPN app down once it leaves the foreground
        // unless the service promotes itself to a foreground service (from
        // Android 14 with a declared type: specialUse, subtype vpn).
        goForeground()
        // The previous session's native teardown may still be finishing.
        try {
            teardown?.join(3000)
        } catch (_: InterruptedException) {
        }
        Thread({ startTunnel(config) }, "yamabiko-tunnel").start()
        return START_STICKY
    }

    /** Runs on the "yamabiko-tunnel" thread: start the core, then raise the adapter. */
    private fun startTunnel(config: String) {
        val state = File(filesDir, "yamabiko-state").apply { mkdirs() }
        val flow = object : mobile.PacketFlow {
            override fun writePacket(packet: ByteArray) {
                val o = out ?: return
                synchronized(writeLock) {
                    try {
                        o.write(packet)
                    } catch (_: Throwable) {
                    }
                }
            }
        }
        val settingsJson = try {
            mobile.Mobile.startTunnel(config, state.path, flow)
        } catch (t: Throwable) {
            Log.w(TAG, "startTunnel failed", t)
            if (!stopping) failStart()
            return
        }
        if (stopping) {
            try {
                mobile.Mobile.stopTunnel()
            } catch (_: Throwable) {
            }
            return
        }
        val settings = try {
            JSONObject(settingsJson)
        } catch (t: Throwable) {
            Log.w(TAG, "bad settings: $settingsJson", t)
            try {
                mobile.Mobile.stopTunnel()
            } catch (_: Throwable) {
            }
            failStart()
            return
        }
        // What the core says the adapter is to be given.
        val pfd = try {
            val b = Builder()
                .setSession("Yamabiko")
                .setMtu(settings.optInt("mtu", 1380))
                .addAddress(settings.getString("address"), settings.getInt("prefix"))
                .addRoute("0.0.0.0", 0)
            if (settings.optBoolean("ipv6", false)) {
                // IPv6 comes into the adapter too, where the core refuses it,
                // so that nothing goes beside the tunnel and applications
                // fall back to IPv4.
                b.addAddress(V6_ADDR, 64)
                b.addRoute("::", 0)
            }
            settings.optJSONArray("dns")?.let { a ->
                for (i in 0 until a.length()) b.addDnsServer(a.getString(i))
            }
            b.addDisallowedApplication(packageName)
            b.establish()
        } catch (t: Throwable) {
            Log.w(TAG, "establish failed", t)
            null
        }
        if (pfd == null) {
            try {
                mobile.Mobile.stopTunnel()
            } catch (_: Throwable) {
            }
            failStart()
            return
        }
        tun = pfd
        val input = FileInputStream(pfd.fileDescriptor)
        out = FileOutputStream(pfd.fileDescriptor)
        System.setProperty(PROP_VPN_OURS, "1")
        running = true
        starting = false
        Log.i(TAG, "tunnel up: $settingsJson")

        val r = Thread({ readLoop(input, input.channel) }, "yamabiko-tun-read")
        reader = r
        r.start()
        // The core can end by itself (the last path gone): take the VPN down
        // with it, so the phone is not left with a dead adapter.
        Thread({
            while (running && !stopping) {
                try {
                    Thread.sleep(500)
                } catch (_: InterruptedException) {
                    break
                }
                if (running && !mobile.Mobile.tunnelRunning()) {
                    Log.w(TAG, "the core ended: ${mobile.Mobile.tunnelLastError()}")
                    if (!stopping) {
                        tearDown()
                        try {
                            stopForeground(STOP_FOREGROUND_REMOVE)
                        } catch (_: Throwable) {
                        }
                        stopSelf()
                    }
                    break
                }
            }
        }, "yamabiko-tun-watch").start()
    }

    /** Reads the adapter for as long as the tunnel runs: each packet goes to the core. */
    private fun readLoop(input: FileInputStream, ch: FileChannel) {
        val buf = ByteBuffer.allocateDirect(65535)
        val batch = ByteArrayOutputStream(64 * 1500)
        while (running) {
            buf.clear()
            val n = try {
                ch.read(buf)
            } catch (_: ClosedByInterruptException) {
                break
            } catch (_: Throwable) {
                break
            }
            if (n <= 0) continue
            if (!running) break
            batch.reset()
            putPacket(batch, buf, n)
            // What the adapter has waiting beyond the packet just read goes in the same batch:
            // one call through the binding for each packet is what costs.
            var count = 1
            while (count < 64) {
                val waiting = try {
                    input.available()
                } catch (_: Throwable) {
                    0
                }
                if (waiting <= 0) break
                buf.clear()
                val m = try {
                    ch.read(buf)
                } catch (_: Throwable) {
                    -1
                }
                if (m <= 0) break
                putPacket(batch, buf, m)
                count++
            }
            if (!running) break
            try {
                mobile.Mobile.inputPackets(batch.toByteArray())
            } catch (_: Throwable) {
            }
        }
    }

    /** Adds the n bytes just read into buf to the batch: the length in two bytes, then the packet. */
    private fun putPacket(batch: ByteArrayOutputStream, buf: ByteBuffer, n: Int) {
        batch.write((n shr 8) and 0xff)
        batch.write(n and 0xff)
        buf.flip()
        val packet = ByteArray(n)
        buf.get(packet)
        batch.write(packet)
    }

    /** A start that did not come up: take what is left down and drop the service. */
    private fun failStart() {
        starting = false
        tearDown()
        try {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } catch (_: Throwable) {
        }
        stopSelf()
    }

    override fun onRevoke() {
        stopping = true
        tearDown()
        try {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } catch (_: Throwable) {
        }
        stopSelf()
        super.onRevoke()
    }

    override fun onDestroy() {
        Log.i(TAG, "onDestroy")
        stopping = true
        tearDown()
        super.onDestroy()
    }

    /** Takes the adapter and the tunnel down once; safe to call from anywhere but the main thread's callers that wait. */
    private fun tearDown() {
        running = false
        starting = false
        System.setProperty(PROP_VPN_OURS, "0")
        out = null
        reader?.interrupt()
        val dead = tun
        tun = null
        val t = Thread({
            try {
                dead?.close()
            } catch (_: Throwable) {
            }
            try {
                mobile.Mobile.stopTunnel()
            } catch (_: Throwable) {
            }
        }, "yamabiko-tun-teardown")
        teardown = t
        t.start()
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
        private const val TAG = "YamabikoVpn"
        private const val CHANNEL = "yamabiko_vpn"
        private const val NOTIF_ID = 31980
        private const val EXTRA_CONFIG = "config"
        private const val EXTRA_STOP = "stop"
        private const val V6_ADDR = "fd79:616d:6162::2"

        /** Set by the service (same process) once establish() returned. */
        const val PROP_VPN_OURS = "yamabiko.vpn.ours"

        /** The last teardown's native stop; a new start waits it out (shared across instances). */
        @Volatile private var teardown: Thread? = null
    }
}
