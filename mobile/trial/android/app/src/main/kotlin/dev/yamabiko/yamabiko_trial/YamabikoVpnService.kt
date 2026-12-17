package dev.yamabiko.yamabiko_trial

import android.app.Service
import android.content.Intent
import android.net.VpnService
import android.os.IBinder
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.ConcurrentHashMap

/**
 * The tunnel that feeds the Go core's SOCKS proxy all of the phone's traffic.
 *
 * This is a tun2socks: [establishVpn] raises a TUN interface, the run loop
 * reads the IP packets the kernel hands it, and relays each TCP connection and
 * UDP flow to the proxy the core listens on at 127.0.0.1:1080. The only thing
 * leaving the phone is the proxy's own tunnel to the exit.
 *
 * The service is kept alive by the system once the VPN is up (the key icon in
 * the status bar), so it needs no foreground notification.
 */
class YamabikoVpnService : VpnService() {
    private var tun: android.os.ParcelFileDescriptor? = null
    private var tunIn: FileInputStream? = null
    private var tunOut: FileOutputStream? = null
    private val tunLock = Any()
    private var thread: Thread? = null

    @Volatile private var running = false
    private var socksHost = "127.0.0.1"
    private var socksPort = 1080

    private val conns = ConcurrentHashMap<String, TcpConn>()

    /** UDP replies are waiting on, keyed by the server we queried, oldest first. */
    private val pendingUdp = ConcurrentHashMap<String, ArrayDeque<UdpFlow>>()
    private var udp: UdpRelay? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (running) return START_STICKY
        intent?.getStringExtra(EXTRA_SOCKS)?.let { parseSocksWith(it) }
        if (!establishVpn()) {
            stopSelf()
            return START_NOT_STICKY
        }
        running = true
        val t = Thread({ run() }, "yamabiko-tun2socks")
        thread = t
        t.start()
        return START_STICKY
    }

    private fun parseSocksWith(s: String) {
        val idx = s.lastIndexOf(':')
        if (idx > 0) {
            socksHost = s.substring(0, idx)
            socksPort = s.substring(idx + 1).toIntOrNull() ?: 1080
        } else {
            socksHost = s
            socksPort = 1080
        }
    }

    private fun establishVpn(): Boolean {
        return try {
            val pfd = Builder()
                .setSession("Yamabiko")
                .addAddress(TUN_ADDR, 32)
                .addRoute("0.0.0.0", 0)
                .addDnsServer(DNS)
                .setMtu(MTU)
                .establish()
                ?: return false // system refused the tunnel (e.g. another VPN up)
            tun = pfd
            tunIn = FileInputStream(pfd.fileDescriptor)
            tunOut = FileOutputStream(pfd.fileDescriptor)
            true
        } catch (_: Throwable) {
            false
        }
    }

    override fun onDestroy() {
        stop()
        super.onDestroy()
    }

    private fun stop() {
        running = false
        try { tunIn?.close() } catch (_: Throwable) {}
        try { tunOut?.close() } catch (_: Throwable) {}
        try { tun?.close() } catch (_: Throwable) {}
        conns.values.forEach { it.close() }
        conns.clear()
        udp?.close()
        udp = null
        pendingUdp.clear()
        tun = null
        tunIn = null
        tunOut = null
    }

    // ---- the run loop ----

    private fun run() {
        val input = tunIn ?: return
        val buffer = ByteArray(65535)
        while (running) {
            val n = try {
                input.read(buffer)
            } catch (_: Throwable) {
                break
            }
            if (n <= 0) break
            try {
                handlePacket(buffer, n)
            } catch (_: Throwable) {
                // one malformed packet must not end the tunnel
            }
        }
        if (running) stopSelf()
    }

    private fun handlePacket(buf: ByteArray, len: Int) {
        if (buf[0].toInt() shr 4 != 4) return // IPv4 only; the config blocks IPv6
        val ihl = (buf[0].toInt() and 0x0f) * 4
        if (len < ihl + 8) return
        val proto = buf[9].toInt() and 0xff
        val src = buf.copyOfRange(12, 16)
        val dst = buf.copyOfRange(16, 20)
        when (proto) {
            6 -> handleTcp(buf, len, ihl, src, dst)
            17 -> handleUdp(buf, len, ihl, src, dst)
            else -> {} // ICMP and the rest: dropped
        }
    }

    // ---- TCP ----

    private fun handleTcp(buf: ByteArray, len: Int, ihl: Int, src: ByteArray, dst: ByteArray) {
        val sport = readU16(buf, ihl)
        val dport = readU16(buf, ihl + 2)
        val seq = readU32(buf, ihl + 4)
        val flags = buf[ihl + 13].toInt() and 0xff
        val dataOffset = (buf[ihl + 12].toInt() and 0xf0) shr 2
        val payloadOff = ihl + dataOffset
        val payloadLen = len - payloadOff
        val syn = flags and FLAG_SYN != 0
        val ack = flags and FLAG_ACK != 0
        val fin = flags and FLAG_FIN != 0
        val rst = flags and FLAG_RST != 0

        val key = flowKey(src, sport, dst, dport)
        if (syn && !ack) {
            val conn = TcpConn(this, src, sport, dst, dport)
            conns[key] = conn
            if (conn.openProxy()) {
                conn.mySeq = 1 // our ISN is 0; the SYN-ACK consumes it
                conn.myAck = seq + 1
                writeTcp(dst, src, dport, sport, conn.mySeq, conn.myAck, FLAG_SYN or FLAG_ACK, buf, 0, 0)
            } else {
                writeTcp(dst, src, dport, sport, 0, seq + 1, FLAG_RST or FLAG_ACK, buf, 0, 0)
                conns.remove(key)
                conn.close()
            }
            return
        }

        val conn = conns[key] ?: return // not established: drop, the peer retransmits
        if (rst) {
            conn.close()
            conns.remove(key)
            return
        }
        if (payloadLen > 0) {
            conn.myAck = seq + payloadLen
            conn.writeToProxy(buf, payloadOff, payloadLen)
        }
        if (fin) {
            conn.myAck = seq + payloadLen + 1
            conn.proxyShutdownOutput()
            conn.clientFin = true
        }
    }

    private fun writeTcp(src: ByteArray, dst: ByteArray, sport: Int, dport: Int, seq: Int, ack: Int, flags: Int, payload: ByteArray, pOff: Int, pLen: Int) {
        val tcpLen = 20 + pLen
        val total = 20 + tcpLen
        val packet = ByteArray(total)
        // IPv4 header
        packet[0] = 0x45
        writeU16(packet, 2, total)
        writeU16(packet, 6, 0x4000) // don't fragment
        packet[8] = 64 // ttl
        packet[9] = 6 // proto TCP
        System.arraycopy(src, 0, packet, 12, 4)
        System.arraycopy(dst, 0, packet, 16, 4)
        writeU16(packet, 10, checksum(packet, 0, 20))
        // TCP header (20 bytes, offsets 20..39)
        writeU16(packet, 20, sport)
        writeU16(packet, 22, dport)
        writeU32(packet, 24, seq)
        writeU32(packet, 28, ack)
        packet[32] = 0x50 // data offset: 5 words
        packet[33] = flags.toByte()
        writeU16(packet, 34, 8192) // window
        if (pLen > 0) System.arraycopy(payload, pOff, packet, 40, pLen)
        writeU16(packet, 36, tcpChecksum(src, dst, 6, packet, 20, tcpLen))
        writeTun(packet)
    }

    // ---- UDP ----

    private fun handleUdp(buf: ByteArray, len: Int, ihl: Int, src: ByteArray, dst: ByteArray) {
        val sport = readU16(buf, ihl)
        val dport = readU16(buf, ihl + 2)
        val payloadOff = ihl + 8
        val payloadLen = len - payloadOff
        if (payloadLen <= 0) return
        val relay = udp ?: UdpRelay(this).also {
            if (!it.open()) {
                udp = null
                return
            }
            udp = it
        }
        relay.send(src, sport, dst, dport, buf, payloadOff, payloadLen)
    }

    /**
     * A datagram came back from [srvAddr]:[srvPort]. Hand its payload to the app
     * that was waiting on that server, oldest query first.
     */
    private fun udpReply(srvAddr: ByteArray, srvPort: Int, data: ByteArray, off: Int, len: Int) {
        if (len <= 0) return
        val key = ipPortKey(srvAddr, srvPort)
        val queue = pendingUdp[key] ?: return
        val flow = queue.removeFirstOrNull() ?: return
        if (queue.isEmpty()) pendingUdp.remove(key)
        writeUdp(srvAddr, flow.ip, srvPort, flow.port, data, off, len)
    }

    private fun writeUdp(src: ByteArray, dst: ByteArray, sport: Int, dport: Int, payload: ByteArray, pOff: Int, pLen: Int) {
        val udpLen = 8 + pLen
        val total = 20 + udpLen
        val packet = ByteArray(total)
        // IPv4 header
        packet[0] = 0x45
        writeU16(packet, 2, total)
        writeU16(packet, 6, 0x4000)
        packet[8] = 64
        packet[9] = 17 // proto UDP
        System.arraycopy(src, 0, packet, 12, 4)
        System.arraycopy(dst, 0, packet, 16, 4)
        writeU16(packet, 10, checksum(packet, 0, 20))
        // UDP header (8 bytes, offsets 20..27); payload at 28
        writeU16(packet, 20, sport)
        writeU16(packet, 22, dport)
        writeU16(packet, 24, udpLen)
        if (pLen > 0) System.arraycopy(payload, pOff, packet, 28, pLen)
        val ck = udpChecksum(src, dst, packet, 20, udpLen)
        if (ck != 0) writeU16(packet, 26, ck) // 0 means "no checksum" for UDP
        writeTun(packet)
    }

    private fun writeTun(packet: ByteArray) {
        val out = tunOut ?: return
        synchronized(tunLock) {
            try {
                out.write(packet)
                out.flush()
            } catch (_: Throwable) {}
        }
    }

    // ---- a TCP connection relayed to the proxy ----

    inner class TcpConn(
        private val svc: YamabikoVpnService,
        private val srcIp: ByteArray,
        private val sport: Int,
        private val dstIp: ByteArray,
        private val dport: Int,
    ) {
        private var socket: Socket? = null
        private var out: OutputStream? = null
        @Volatile var mySeq = 0
        @Volatile var myAck = 0
        @Volatile var clientFin = false

        fun openProxy(): Boolean {
            return try {
                val s = Socket()
                s.connect(InetSocketAddress(svc.socksHost, svc.socksPort), 8000)
                socksHandshake(s, dstIp, dport)
                socket = s
                out = s.outputStream
                val t = Thread({ proxyReader() }, "yamabiko-tcp")
                t.isDaemon = true
                t.start()
                true
            } catch (_: Throwable) {
                false
            }
        }

        private fun socksHandshake(s: Socket, dst: ByteArray, dport: Int) {
            val o = s.outputStream
            o.write(byteArrayOf(5, 1, 0)) // ver 5, one method: no auth
            o.flush()
            readFully(s.inputStream, 2)
            val req = ByteArray(10)
            req[1] = 1 // CONNECT
            req[3] = 1 // IPv4
            System.arraycopy(dst, 0, req, 4, 4)
            req[8] = (dport shr 8).toByte()
            req[9] = (dport and 0xff).toByte()
            o.write(req)
            o.flush()
            val hdr = ByteArray(4)
            readFully(s.inputStream, hdr)
            val atyp = hdr[3].toInt() and 0xff
            when (atyp) {
                1 -> { readFully(s.inputStream, 4); readFully(s.inputStream, 2) }
                3 -> { val l = s.inputStream.read(); readFully(s.inputStream, l); readFully(s.inputStream, 2) }
                4 -> { readFully(s.inputStream, 16); readFully(s.inputStream, 2) }
            }
        }

        private fun proxyReader() {
            val s = socket ?: return
            val input = try { s.inputStream } catch (_: Throwable) { return }
            val buf = ByteArray(32768)
            try {
                while (!clientFin) {
                    val n = input.read(buf)
                    if (n <= 0) break
                    svc.writeTcp(dstIp, srcIp, dport, sport, mySeq, myAck, FLAG_PSH or FLAG_ACK, buf, 0, n)
                    mySeq += n
                }
            } catch (_: Throwable) {}
            // the proxy closed: tell the app with a FIN
            try {
                svc.writeTcp(dstIp, srcIp, dport, sport, mySeq, myAck, FLAG_FIN or FLAG_ACK, buf, 0, 0)
                mySeq += 1
            } catch (_: Throwable) {}
            close()
            svc.conns.remove(flowKey(srcIp, sport, dstIp, dport))
        }

        fun writeToProxy(buf: ByteArray, off: Int, len: Int) {
            try {
                out?.write(buf, off, len)
                out?.flush()
            } catch (_: Throwable) {
                close()
            }
        }

        fun proxyShutdownOutput() {
            try { socket?.shutdownOutput() } catch (_: Throwable) {}
        }

        fun close() {
            try { socket?.close() } catch (_: Throwable) {}
            socket = null
            out = null
        }
    }

    // ---- a UDP association relayed to the proxy ----

    /**
     * The SOCKS5 UDP data plane: a TCP connection carries the ASSOCIATE command
     * and learns the relay's UDP address, then datagrams flow over a separate
     * [DatagramSocket] to that relay and back.
     */
    inner class UdpRelay(private val svc: YamabikoVpnService) {
        private var assoc: Socket? = null // TCP, for the ASSOCIATE command
        private var udp: DatagramSocket? = null // UDP, for the datagrams
        private var relayHost = ""
        private var relayPort = 0

        fun open(): Boolean {
            return try {
                val s = Socket()
                s.connect(InetSocketAddress(svc.socksHost, svc.socksPort), 8000)
                val o = s.outputStream
                o.write(byteArrayOf(5, 1, 0)) // ver 5, no auth
                o.flush()
                readFully(s.inputStream, 2)
                val req = ByteArray(10)
                req[1] = 3 // UDP ASSOCIATE
                req[3] = 1 // IPv4; bind address 0.0.0.0:0 (the zeroed bytes)
                o.write(req)
                o.flush()
                val hdr = ByteArray(4)
                readFully(s.inputStream, hdr)
                if (hdr[1].toInt() != 0) { s.close(); return false } // associate refused
                val atyp = hdr[3].toInt() and 0xff
                var host = ""
                when (atyp) {
                    1 -> {
                        val a = ByteArray(4)
                        readFully(s.inputStream, a)
                        host = a.joinToString(".") { (it.toInt() and 0xff).toString() }
                    }
                    3 -> {
                        val l = s.inputStream.read()
                        val a = ByteArray(l)
                        readFully(s.inputStream, a)
                        host = String(a)
                    }
                    else -> { s.close(); return false }
                }
                val lo = s.inputStream.read()
                val hi = s.inputStream.read()
                relayPort = ((lo and 0xff) shl 8) or (hi and 0xff)
                relayHost = host
                assoc = s
                udp = DatagramSocket() // ephemeral; the relay answers here
                val t = Thread({ udpReader() }, "yamabiko-udp")
                t.isDaemon = true
                t.start()
                true
            } catch (_: Throwable) {
                false
            }
        }

        fun send(appIp: ByteArray, appPort: Int, srvIp: ByteArray, srvPort: Int, buf: ByteArray, off: Int, len: Int) {
            // remember which app to answer, keyed by the server we query
            val srvKey = ipPortKey(srvIp, srvPort)
            svc.pendingUdp.getOrPut(srvKey) { ArrayDeque() }.addLast(UdpFlow(appIp, appPort))
            try {
                val head = ByteArray(10)
                head[3] = 1 // IPv4
                // the final destination the relay sends to: the server
                System.arraycopy(srvIp, 0, head, 4, 4)
                head[8] = (srvPort shr 8).toByte()
                head[9] = (srvPort and 0xff).toByte()
                val packet = ByteArray(head.size + len)
                System.arraycopy(head, 0, packet, 0, head.size)
                System.arraycopy(buf, off, packet, head.size, len)
                udp?.send(DatagramPacket(packet, packet.size, InetAddress.getByName(relayHost), relayPort))
            } catch (_: Throwable) {}
        }

        private fun udpReader() {
            val sock = udp ?: return
            val buf = ByteArray(65535)
            try {
                while (true) {
                    val pkt = DatagramPacket(buf, buf.size)
                    sock.receive(pkt)
                    val data = pkt.data
                    var o = 3 // skip RSV(2) + FRAG(1)
                    val atyp = data[o].toInt() and 0xff
                    o++
                    var addr: ByteArray? = null
                    when (atyp) {
                        1 -> { addr = data.copyOfRange(o, o + 4); o += 4 }
                        3 -> { val l = data[o].toInt() and 0xff; o++; addr = data.copyOfRange(o, o + l); o += l }
                        4 -> { addr = data.copyOfRange(o, o + 16); o += 16 }
                    }
                    if (addr == null || o + 2 > pkt.length) continue
                    val port = ((data[o].toInt() and 0xff) shl 8) or (data[o + 1].toInt() and 0xff)
                    o += 2
                    svc.udpReply(addr!!, port, data, o, pkt.length - o)
                }
            } catch (_: Throwable) {}
        }

        fun close() {
            try { udp?.close() } catch (_: Throwable) {}
            try { assoc?.close() } catch (_: Throwable) {}
            udp = null
            assoc = null
        }
    }

    // ---- helpers ----

    companion object {
        private const val EXTRA_SOCKS = "socks"
        private const val TUN_ADDR = "10.9.0.2"
        private const val DNS = "1.1.1.1"
        private const val MTU = 1380
        private const val FLAG_FIN = 0x01
        private const val FLAG_SYN = 0x02
        private const val FLAG_RST = 0x04
        private const val FLAG_PSH = 0x08
        private const val FLAG_ACK = 0x10

        private fun readU16(b: ByteArray, o: Int) = ((b[o].toInt() and 0xff) shl 8) or (b[o + 1].toInt() and 0xff)
        private fun readU32(b: ByteArray, o: Int) =
            ((b[o].toInt() and 0xff) shl 24) or ((b[o + 1].toInt() and 0xff) shl 16) or
                ((b[o + 2].toInt() and 0xff) shl 8) or (b[o + 3].toInt() and 0xff)
        private fun writeU16(b: ByteArray, o: Int, v: Int) {
            b[o] = (v shr 8).toByte()
            b[o + 1] = (v and 0xff).toByte()
        }
        private fun writeU32(b: ByteArray, o: Int, v: Int) {
            b[o] = (v shr 24).toByte()
            b[o + 1] = (v shr 16).toByte()
            b[o + 2] = (v shr 8).toByte()
            b[o + 3] = v.toByte()
        }

        private fun flowKey(src: ByteArray, sport: Int, dst: ByteArray, dport: Int) =
            "${src.contentToString()}:$sport->${dst.contentToString()}:$dport"
        private fun ipPortKey(ip: ByteArray, port: Int) = "${ip.contentToString()}:$port"

        private fun checksum(bytes: ByteArray, off: Int, len: Int): Int {
            var sum = 0L
            var i = off
            val end = off + len
            while (i < end - 1) {
                sum += ((bytes[i].toInt() and 0xff) shl 8) or (bytes[i + 1].toInt() and 0xff)
                i += 2
            }
            if (i < end) sum += (bytes[i].toInt() and 0xff) shl 8
            while (sum shr 16 != 0L) sum = (sum and 0xffffL) + (sum shr 16)
            return (sum.inv() and 0xffff).toInt()
        }

        private fun tcpChecksum(src: ByteArray, dst: ByteArray, proto: Int, seg: ByteArray, segOff: Int, segLen: Int): Int {
            val total = 12 + segLen
            val buf = ByteArray(total)
            System.arraycopy(src, 0, buf, 0, 4)
            System.arraycopy(dst, 0, buf, 4, 4)
            buf[9] = proto.toByte()
            writeU16(buf, 10, segLen)
            System.arraycopy(seg, segOff, buf, 12, segLen)
            return checksum(buf, 0, total)
        }

        private fun udpChecksum(src: ByteArray, dst: ByteArray, seg: ByteArray, segOff: Int, segLen: Int): Int {
            val total = 12 + segLen
            val buf = ByteArray(total)
            System.arraycopy(src, 0, buf, 0, 4)
            System.arraycopy(dst, 0, buf, 4, 4)
            buf[9] = 17.toByte()
            writeU16(buf, 10, segLen)
            System.arraycopy(seg, segOff, buf, 12, segLen)
            return checksum(buf, 0, total)
        }

        /** Skip [n] bytes of the stream. */
        private fun readFully(input: InputStream, n: Int) {
            val buf = ByteArray(n)
            var got = 0
            while (got < n) {
                val r = input.read(buf, got, n - got)
                if (r <= 0) break
                got += r
            }
        }

        /** Read [buf.size] bytes of the stream into [buf]. */
        private fun readFully(input: InputStream, buf: ByteArray) {
            var got = 0
            while (got < buf.size) {
                val r = input.read(buf, got, buf.size - got)
                if (r <= 0) break
                got += r
            }
        }
    }
}

/** A UDP flow the relay is waiting a reply for, keyed by the app's endpoint. */
class UdpFlow(val ip: ByteArray, val port: Int)