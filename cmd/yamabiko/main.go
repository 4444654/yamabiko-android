// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// Command yamabiko is tsubasa's client: a TUN split-tunnel VPN configured from a
// TOML file. It carries the whole IP flow over the tsubasa wire (dodging the
// path's drop window, recovering loss with FEC), and keeps China IPs on the
// direct path while sending everything else through the tunnel — so routing
// "just works" for the common case. Rules by application and by name refine
// it (see the README).
//
// Linux (/dev/net/tun) and Windows (Wintun) are supported; needs root on Linux
// or Administrator on Windows. On Windows, place wintun.dll (from wintun.net)
// next to yamabiko.exe.
//
//	TSUBASA_PASSWORD=… yamabiko -config /etc/tsubasa/yamabiko.toml
//
// (named after the Tōhoku Shinkansen やまびこ — a mountain echo — to match tsubasa.)
package main

import (
	"context"
	"crypto/tls"
	"flag"
	"fmt"
	"log"
	"net"
	"net/netip"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"

	"github.com/AFK-in-RL/tsubasa/conf"
	"github.com/AFK-in-RL/tsubasa/metrics"
	"github.com/AFK-in-RL/tsubasa/netcfg"
	"github.com/AFK-in-RL/tsubasa/relay"
	"github.com/AFK-in-RL/tsubasa/streamconn"
	"github.com/AFK-in-RL/tsubasa/tun"
	"github.com/AFK-in-RL/tsubasa/version"
	"github.com/AFK-in-RL/yamabiko/internal/appengine"
	"github.com/AFK-in-RL/yamabiko/internal/approute"
	"github.com/AFK-in-RL/yamabiko/internal/chnroute"
	"github.com/AFK-in-RL/yamabiko/internal/names"
	"github.com/AFK-in-RL/yamabiko/internal/netstack"
	"github.com/AFK-in-RL/yamabiko/internal/procmatch"
)

// knownKeys is every config key yamabiko reads. Unknown keys are rejected so a
// typo cannot silently disable a security or routing setting.
var knownKeys = map[string]bool{
	"password": true, "server": true, "tun-addr": true, "tun": true,
	"tun-mtu": true, "mtu": true, "window": true, "policy": true,
	"calibrate": true, "pmtu": true, "keepalive": true, "report": true,
	"autotune": true, "verbose": true, "metrics": true,
	"exits": true, "active": true, "control": true, "nodes": true,
	"fec.enabled": true, "fec.gen": true, "fec.min": true, "fec.target": true, "fec.harq": true,
	"cc.enabled": true, "cc.compete": true,
	"obfs.enabled": true, "obfs.prefix": true,
	"route.china-direct": true, "route.direct": true, "route.rules": true, "route.ipv6": true,
	"dns":          true,
	"apps.enabled": true, "apps.smart-dns": true,
	"apps.direct": true, "apps.smart": true, "apps.proxy": true,
	"transport": true, "tcp-sni": true, "tcp-insecure": true,
	"socks-listen": true, "reorder": true, "paths": true,
	"subscription.url": true, "subscription.updated": true, "subscription.nodes": true,
	"names.enabled": true, "names.auto": true, "names.domestic": true, "names.probe": true, "names.subnet": true,
	"names.remember": true,
}

func main() {
	cfgPath := flag.String("config", "", "path to yamabiko.toml (default: ./yamabiko.toml then /etc/tsubasa/yamabiko.toml)")
	verbose := flag.Bool("v", false, "verbose logging (also config: verbose = true)")
	showVersion := flag.Bool("version", false, "print the version and the wire protocol it speaks, and exit")
	flag.Parse()
	if *showVersion {
		version.Print("yamabiko")
		return
	}
	log.SetOutput(logOutput(os.Stderr))

	path := *cfgPath
	if path == "" {
		path = findConfig()
	}
	if path == "" {
		log.Fatal("yamabiko: no config found (pass -config, or put yamabiko.toml in . or /etc/tsubasa/)")
	}
	doc, err := conf.ParseFile(path)
	if err != nil {
		log.Fatalf("yamabiko: %v", err)
	}
	if err := validateYamabikoDoc(doc); err != nil {
		log.Fatalf("yamabiko: invalid config: %v", err)
	}

	// Password: env wins over the file, so it can stay out of the config.
	pw := configPassword(doc)

	// Exits come from either the structured `nodes` list (each node self-contained
	// — its own server/password/transport/obfs) or the legacy `exits`/`server`
	// keys (sharing the global password). `nodes` takes precedence.
	nodes, err := nodesFromDoc(doc)
	if err != nil {
		log.Fatalf("yamabiko: %v", err)
	}
	if pw == "" {
		if len(nodes) == 0 {
			log.Fatal("yamabiko: password required (TSUBASA_PASSWORD env or password= in config)")
		}
		for _, n := range nodes {
			if n.Password == "" {
				log.Fatalf("yamabiko: node %q has no password and no global password is configured", n.Name)
			}
		}
	}
	var exitNames []string
	var addrs []*net.UDPAddr
	if len(nodes) > 0 {
		for _, n := range nodes {
			exitNames = append(exitNames, n.Name)
		}
	} else {
		var err error
		exitNames, addrs, err = parseExits(doc)
		if err != nil {
			log.Fatalf("yamabiko: %v", err)
		}
	}
	tunAddr := doc.Str("tun-addr", "")
	if tunAddr == "" && strings.TrimSpace(doc.Str("socks-listen", "")) == "" {
		log.Fatal("yamabiko: tun-addr required (e.g. tun-addr = \"10.9.0.2/24\")")
	}

	win, err := relay.ParseWindowIPTotal(doc.Str("window", "auto"))
	if err != nil {
		log.Fatalf("yamabiko: window: %v", err)
	}
	pol, err := relay.ParsePolicy(doc.Str("policy", "auto"))
	if err != nil {
		log.Fatalf("yamabiko: policy: %v", err)
	}
	tp, err := parseYamabikoTransport(doc.Str("transport", "udp"))
	if err != nil {
		log.Fatalf("yamabiko: %v", err)
	}

	cfg := relay.Config{
		PSK: pskFor(pw), Win: win, MaxWire: doc.Int("mtu", 1452), Policy: pol,
		Calibrate: doc.Bool("calibrate", true),
		FEC:       relay.FECConfig{Enabled: doc.Bool("fec.enabled", false), MaxGen: doc.Int("fec.gen", 16), MinRedundancy: doc.Int("fec.min", 1), ResidualTarget: doc.Float("fec.target", 0), HARQ: doc.Bool("fec.harq", true)},
		CC:        doc.Bool("cc.enabled", false), CCCompete: doc.Bool("cc.compete", false),
		Obfs: doc.Bool("obfs.enabled", false), ObfsPrefix: doc.Str("obfs.prefix", "none"),
		Reorder:   doc.Bool("reorder", true),
		Paths:     doc.Int("paths", 1),
		BlockIPv6: blockIPv6(doc),
		Transport: relayTransportForYamabiko(tp),
		Autotune:  doc.Dur("autotune", 0), Report: doc.Dur("report", 0),
	}
	cfg.Measure = cfg.CC || cfg.Autotune > 0 || cfg.Report > 0
	cfg.Calib.DiscoverMTU = doc.Bool("pmtu", true)
	if *verbose || doc.Bool("verbose", false) {
		cfg.Logger = log.New(log.Writer(), "yamabiko ", log.LstdFlags|log.Lmsgprefix)
		cfg.Calib.Logger = cfg.Logger
	}
	if cfg.Report > 0 {
		cfg.OnReport = func(s string) { fmt.Print(s) }
	}
	activeNode, haveNode := pickNode(nodes, doc.Str("active", ""))
	if len(nodes) > 0 && !haveNode {
		log.Fatalf("yamabiko: active node %q does not exist", doc.Str("active", ""))
	}
	activeNodeBuild := nodeBuild{}
	if haveNode {
		activeNodeBuild = applyNode(cfg, activeNode, cfg.PSK)
		if err := activeNodeBuild.Cfg.Validate(); err != nil {
			log.Fatalf("yamabiko: node %q config: %v", activeNode.Name, err)
		}
	} else if err := cfg.Validate(); err != nil {
		log.Fatalf("yamabiko: %v", err)
	}

	// SOCKS/HTTP "system proxy" mode: no TUN, no admin — a netstack originates
	// proxied connections over the tunnel. Mutually exclusive with the TUN path.
	if socksAddr := strings.TrimSpace(doc.Str("socks-listen", "")); socksAddr != "" {
		if err := runSocksMode(doc, cfg, addrs, exitNames, socksAddr, path); err != nil {
			log.Fatalf("yamabiko: socks mode: %v", err)
		}
		return
	}

	dev, err := tun.Open(doc.Str("tun", "yamabiko0"))
	if err != nil {
		log.Fatalf("yamabiko: open TUN (needs root on Linux / Administrator on Windows): %v", err)
	}
	defer dev.Close()
	if err := netcfg.SetupTun(dev.Name(), tunAddr, doc.Int("tun-mtu", 1380)); err != nil {
		log.Fatalf("yamabiko: configure %s: %v", dev.Name(), err)
	}
	log.Printf("yamabiko: %s up, addr %s mtu %d", dev.Name(), tunAddr, doc.Int("tun-mtu", 1380))

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	// Per-app routing (model B), opt-in via apps.enabled. When on, each TUN
	// packet is classified by its owning app (procmatch) into a bucket
	// (approute): smart flows get their DNS steered to an overseas resolver;
	// direct flows bypass the tunnel through the native netstack; if the physical
	// interface cannot be resolved they safely fall back to the tunnel.
	// Off (default) => the plain split tunnel, byte-for-byte unchanged.
	var engine *appengine.Engine
	var nsEngine *netstack.Engine
	// The physical interface is found now, before SetupSplitRoutes makes the
	// TUN the default route, so that the lookup still resolves to it.
	physIdx, physName := physicalInterface()
	rulesRaw, _ := splitRules(doc.Strs("route.rules"))
	if doc.Bool("apps.enabled", false) || len(rulesRaw) > 0 {
		pol := approute.NewPolicy(doc.Strs("apps.direct"), doc.Strs("apps.smart"), doc.Strs("apps.proxy"))
		if err := applyRules(pol, rulesRaw); err != nil {
			log.Fatalf("yamabiko: %v", err)
		}
		if !pol.Empty() {
			resolver, err := parseIPv4ConfigAddr("apps.smart-dns", doc.Str("apps.smart-dns", "1.1.1.1"), "1.1.1.1")
			if err != nil {
				log.Fatalf("yamabiko: %v", err)
			}
			sinks := appengine.Sinks{}
			// Native "direct" engine: a gVisor netstack terminates direct flows
			// and re-dials them out the physical NIC, bypassing the TUN.
			if idx, name := physIdx, physName; idx > 0 {
				ns, nserr := netstack.New(uint32(doc.Int("tun-mtu", 1380)),
					netstack.NewBoundDialer(idx, name),
					func(p []byte) error { _, e := dev.Write(p); return e })
				if nserr != nil {
					log.Printf("yamabiko: netstack init: %v (direct -> proxy)", nserr)
				} else {
					nsEngine = ns
					go ns.Run(ctx)
					sinks.ToDirect = func(p []byte) error { ns.Inject(p); return nil }
					log.Printf("yamabiko: native direct engine on physical iface %s (#%d)", name, idx)
				}
			} else {
				log.Print("yamabiko: no physical interface found; direct -> proxy")
			}
			engine = appengine.New(approute.NewRouter(pol, procmatch.New()), netip.Addr{}, resolver, sinks)
			log.Printf("yamabiko: per-app routing ON — smart-dns=%s", resolver)
		}
	}
	if nsEngine != nil {
		defer nsEngine.Close()
	}

	// The node's server is resolved now, once: the split routes pin this
	// address outside the tunnel, and the names desk must leave it alone.
	if haveNode {
		a, rerr := net.ResolveUDPAddr("udp", activeNodeBuild.Addr)
		if rerr != nil {
			log.Fatalf("yamabiko: node %q address %q: %v", activeNode.Name, activeNodeBuild.Addr, rerr)
		}
		addrs = []*net.UDPAddr{a}
	}
	// Split tunnel: China (+ any user extras) stay direct; everything else goes
	// through the tunnel.
	chinaDirect := doc.Bool("route.china-direct", true)
	var direct []string
	if chinaDirect {
		direct = append(direct, chnroute.CIDRs()...)
	}
	direct = append(direct, doc.Strs("route.direct")...)

	// The names desk reads the DNS questions on the adapter and sends each name
	// the way its rule or a probe says (internal/names).
	var desk *names.Desk
	var waitDesk = func() {}
	nc, err := parseNamesConfig(doc) // validated at startup
	if err != nil {
		log.Fatalf("yamabiko: %v", err)
	}
	if nc.Enabled {
		rules, err := nameRules(doc, path)
		if err != nil {
			log.Fatalf("yamabiko: %v", err)
		}
		hosts, err := netcfg.NewHostRoutes(dev.Name())
		if err != nil {
			log.Fatalf("yamabiko: names: %v", err)
		}
		skip := append(append(append([]netip.Addr(nil), nc.Domestic...), nc.Probe...), dnsOrNone(doc)...)
		for _, a := range addrs {
			if ip, ok := netip.AddrFromSlice(a.IP.To4()); ok {
				skip = append(skip, ip)
			}
		}
		desk, err = newDesk(deskParts{
			cfg: nc, rules: rules, direct: direct, skip: skip, refuse6: blockIPv6(doc),
			physIndex: physIdx, physName: physName,
			write: func(p []byte) error { _, e := dev.Write(p); return e },
			hosts: hosts,
			logf:  log.Printf,
		})
		if err != nil {
			log.Fatalf("yamabiko: names: %v", err)
		}
		cacheData, cacheKeyPath := cachePaths(dev.Name())
		cache := openNamesCache(desk, nc, direct, cacheData, cacheKeyPath)
		waitDesk = runDesk(ctx, desk, hosts, cache)
		log.Printf("yamabiko: names desk ON — %d rules, auto=%v, domestic %v, probes ask %v for %v",
			rules.Len(), nc.Auto, nc.Domestic, nc.Probe, nc.Subnet)
	}
	defer func() { stop(); waitDesk() }()
	// The desk sees a question before the per-application engine may steer it,
	// and an answer after the engine has undone that.
	switch {
	case desk != nil && engine != nil:
		cfg.Router = relay.Routers{desk, engine}
	case desk != nil:
		cfg.Router = desk
	case engine != nil:
		cfg.Router = engine
	}
	if haveNode {
		// activeNodeBuild was derived before the routers existed; keep the
		// per-node copy in sync so nodes mode does not bypass them.
		activeNodeBuild.Cfg.Router = cfg.Router
	}

	// The transport value was validated before any TUN or route changes.
	var client relay.Transport
	started := false // the auto case calls Start() itself (to detect UDP failure)
	switch {
	case haveNode:
		// Structured per-node path: build from the active node's own server/
		// password/transport/obfs. Single active node — switching across
		// heterogeneous nodes means a rebuild, so restart with a different
		// `active` (use same-credential `exits` for live make-before-break).
		n, nb := activeNode, activeNodeBuild
		a := addrs[0] // resolved above; SetupSplitRoutes pins it off the tunnel
		if nb.UseTCP {
			var tlsConf *tls.Config
			if nb.SNI != "" {
				tlsConf = streamconn.ClientTLSConfig(nb.SNI, doc.Bool("tcp-insecure", false))
			}
			// Reuse the resolved IP that route setup pins outside the tunnel;
			// resolving the hostname again on reconnect could choose an unpinned IP.
			client = relay.NewStreamTunClient(dev, relay.StreamDialer(a.String(), tlsConf), nb.Cfg)
		} else {
			client = relay.NewTunClient(dev, []*net.UDPAddr{a}, nb.Cfg, doc.Dur("keepalive", 15*time.Second))
		}
		exitNames = []string{n.Name}
		log.Printf("yamabiko: node %q via %s (tcp=%v obfs=%v)", n.Name, nb.Addr, nb.UseTCP, nb.Cfg.Obfs)
	case tp == yamabikoTransportTCP:
		var tlsConf *tls.Config
		if sni := strings.TrimSpace(doc.Str("tcp-sni", "")); sni != "" {
			tlsConf = streamconn.ClientTLSConfig(sni, doc.Bool("tcp-insecure", false))
		}
		client = relay.NewStreamTunClient(dev, relay.StreamDialer(addrs[0].String(), tlsConf), cfg)
		log.Printf("yamabiko: transport=tcp (tls=%v) -> %s", tlsConf != nil, addrs[0])
	case tp == yamabikoTransportAutoTCP:
		// Try UDP first; if it doesn't establish quickly (UDP blocked/QoS'd),
		// give up and fall back to the TCP stream transport to the same server.
		udpCtx, udpCancel := context.WithCancel(ctx)
		defer udpCancel()
		udpCli := relay.NewTunClient(dev, addrs, cfg, doc.Dur("keepalive", 15*time.Second))
		udpDone := make(chan error, 1)
		go func() { udpDone <- udpCli.Start(udpCtx) }()
		select {
		case err := <-udpDone:
			if err != nil {
				log.Fatalf("yamabiko: %v", err)
			}
			client = udpCli
			log.Printf("yamabiko: transport=auto -> UDP established (%s)", addrs[0])
		case <-time.After(8 * time.Second):
			udpCancel() // stop the UDP handshake retries
			<-udpDone
			udpCli.Wait()
			var tlsConf *tls.Config
			if sni := strings.TrimSpace(doc.Str("tcp-sni", "")); sni != "" {
				tlsConf = streamconn.ClientTLSConfig(sni, doc.Bool("tcp-insecure", false))
			}
			sc := relay.NewStreamTunClient(dev, relay.StreamDialer(addrs[0].String(), tlsConf), cfg)
			if err := sc.Start(ctx); err != nil {
				log.Fatalf("yamabiko: transport=auto TCP fallback: %v", err)
			}
			client = sc
			log.Printf("yamabiko: transport=auto -> UDP timed out, using TCP (tls=%v) -> %s", tlsConf != nil, addrs[0])
		}
		started = true
	case tp == yamabikoTransportFakeTCP || tp == yamabikoTransportFakeTCPAuto:
		client = relay.NewTunClient(dev, addrs, cfg, doc.Dur("keepalive", 15*time.Second))
		log.Printf("yamabiko: transport=%s -> %s", tp, addrs[0])
	default:
		client = relay.NewTunClient(dev, addrs, cfg, doc.Dur("keepalive", 15*time.Second))
	}
	log.Printf("yamabiko: %s <-> exits %v (active %s, calibrate=%v fec=%v obfs=%v)", dev.Name(), exitNames, exitNames[0], cfg.Calibrate, cfg.FEC.Enabled, cfg.Obfs)
	if !started { // the auto case already Start()ed its chosen transport
		if err := client.Start(ctx); err != nil {
			log.Fatalf("yamabiko: %v", err)
		}
	}
	if engine != nil {
		go func() {
			t := time.NewTicker(30 * time.Second)
			defer t.Stop()
			for {
				select {
				case <-ctx.Done():
					return
				case <-t.C:
					engine.Maintain(5 * time.Minute)
				}
			}
		}()
	}
	if addr := doc.Str("metrics", ""); addr != "" {
		stop, err := metrics.Serve(addr, client.Stats, client.Hops)
		if err != nil {
			log.Fatalf("yamabiko: metrics: %v", err)
		}
		defer stop()
		log.Printf("yamabiko: metrics at http://%s/ (Prometheus at /metrics)", addr)
	}
	if addr := doc.Str("control", ""); addr != "" {
		controlExits := exitNames
		if n := client.ServerCount(); n >= 0 && n < len(controlExits) {
			controlExits = controlExits[:n]
		}
		stopControl, err := runControl(addr, client, controlExits, path, engine, nsEngine, desk, stop)
		if err != nil {
			log.Fatalf("yamabiko: control: %v", err)
		}
		defer stopControl()
		log.Printf("yamabiko: control plane at http://%s/ (/status · POST /switch?exit=NAME · /logs · POST /quit)", addr)
	}

	// Existing on-link routes (LAN, the tun subnet) are more specific than the
	// tunnel's /1 halves, so they keep working untouched.
	revert, err := netcfg.SetupSplitRoutes(direct, dev.Name(), addrs)
	if err != nil {
		log.Fatalf("yamabiko: split-route setup: %v", err)
	}
	defer revert()
	log.Printf("yamabiko: split tunnel up — %d direct CIDRs (china-direct=%v), default via %s",
		len(direct), chinaDirect, dev.Name())

	// The tunnel carries IPv4. Unless told otherwise, keep the host's IPv6 from
	// leaving beside it: route it into the TUN, where the client refuses it and
	// applications fall back to IPv4.
	if blockIPv6(doc) {
		if undo, err := netcfg.SinkIPv6(dev.Name()); err != nil {
			log.Printf("yamabiko: IPv6 is NOT kept off the physical interface (%v); if this host has IPv6, it bypasses the tunnel", err)
		} else {
			defer undo()
			log.Printf("yamabiko: IPv6 (%s) is refused while the tunnel is up; route.ipv6 = \"direct\" lets it bypass the tunnel instead", netcfg.GlobalIPv6)
		}
	}
	// And names must resolve through the tunnel, or a wrong answer from the
	// local resolver is all the tunnel ever gets to connect to.
	if desk != nil && len(dnsOrNone(doc)) == 0 {
		log.Printf("yamabiko: names: dns = [] leaves the system's resolvers as they are; names are sorted only for questions asked of a resolver the tunnel carries")
	}
	if servers, _ := dnsServers(doc); len(servers) > 0 { // validated at startup
		if undo, err := netcfg.SetupDNS(dev.Name(), servers); err != nil {
			log.Printf("yamabiko: DNS is left as the system has it (%v); names resolve through the tunnel only if the system's resolver is an address routed into it", err)
		} else {
			defer undo()
			log.Printf("yamabiko: DNS via the tunnel: %v (dns = [] leaves the system's resolvers alone)", servers)
		}
	}

	<-ctx.Done()
}

// parseExits builds the ordered exit list from the config: either `exits`
// ("name=host:port" entries) or a plain `server` (scalar/array; name = addr).
// If `active` names one of them, it is moved first so the client starts there.
func parseExits(d *conf.Doc) (names []string, addrs []*net.UDPAddr, err error) {
	type ex struct{ name, addr string }
	var list []ex
	if d.Has("exits") {
		for _, e := range d.Strs("exits") {
			name, addr, ok := strings.Cut(e, "=")
			name, addr = strings.TrimSpace(name), strings.TrimSpace(addr)
			if !ok || name == "" || addr == "" {
				return nil, nil, fmt.Errorf("exit %q must be name=host:port", e)
			}
			list = append(list, ex{name, addr})
		}
	} else {
		for _, s := range d.Strs("server") {
			if s = strings.TrimSpace(s); s != "" {
				list = append(list, ex{s, s}) // name = address
			}
		}
	}
	if len(list) == 0 {
		return nil, nil, fmt.Errorf(`no exits configured (set exits=["name=host:port",...] or server="host:port")`)
	}
	if active := strings.TrimSpace(d.Str("active", "")); active != "" {
		found := false
		for i := range list {
			if list[i].name == active {
				list[0], list[i] = list[i], list[0]
				found = true
				break
			}
		}
		if !found {
			return nil, nil, fmt.Errorf("active exit %q does not exist", active)
		}
	}
	for _, e := range list {
		a, rerr := net.ResolveUDPAddr("udp", e.addr)
		if rerr != nil {
			return nil, nil, fmt.Errorf("resolve exit %q (%s): %w", e.name, e.addr, rerr)
		}
		names = append(names, e.name)
		addrs = append(addrs, a)
	}
	return names, addrs, nil
}

// physicalInterface finds the interface index and name that currently reaches
// the internet — used to pin the native direct engine's sockets to the physical
// NIC. It must be called before the TUN becomes the default route. Returns
// index 0 if it cannot be determined.
func physicalInterface() (index int, name string) {
	c, err := net.Dial("udp", "8.8.8.8:80") // no packets sent; just picks a source
	if err != nil {
		return 0, ""
	}
	defer c.Close()
	local := c.LocalAddr().(*net.UDPAddr).IP
	ifaces, err := net.Interfaces()
	if err != nil {
		return 0, ""
	}
	for _, ifc := range ifaces {
		addrs, _ := ifc.Addrs()
		for _, a := range addrs {
			var ip net.IP
			switch v := a.(type) {
			case *net.IPNet:
				ip = v.IP
			case *net.IPAddr:
				ip = v.IP
			}
			if ip != nil && ip.Equal(local) {
				return ifc.Index, ifc.Name
			}
		}
	}
	return 0, ""
}

// defaultDNS are the resolvers the TUN adapter is given when the config names
// none: two public resolvers outside the China address set, so queries to them
// are routed into the tunnel.
var defaultDNS = []string{"1.1.1.1", "8.8.8.8"}

// dnsOrNone is dnsServers for a config already validated.
func dnsOrNone(d *conf.Doc) []netip.Addr {
	s, _ := dnsServers(d)
	return s
}

// dnsServers is the `dns` key: the resolvers to hand the TUN adapter. Unset means
// defaultDNS; an empty list leaves the system's DNS alone.
func dnsServers(d *conf.Doc) ([]netip.Addr, error) {
	raw := defaultDNS
	if d.Has("dns") {
		raw = d.Strs("dns")
	}
	var out []netip.Addr
	for _, s := range raw {
		if s = strings.TrimSpace(s); s == "" {
			continue
		}
		a, err := parseIPv4ConfigAddr("dns", s, "")
		if err != nil {
			return nil, err
		}
		out = append(out, a)
	}
	return out, nil
}

const (
	routeIPv6Block  = "block"  // refuse IPv6 while the tunnel is up (the default)
	routeIPv6Direct = "direct" // leave IPv6 to the physical interface, outside the tunnel
)

// parseRouteIPv6 is the `route.ipv6` key.
func parseRouteIPv6(raw string) (string, error) {
	switch v := strings.ToLower(strings.TrimSpace(raw)); v {
	case "", routeIPv6Block:
		return routeIPv6Block, nil
	case routeIPv6Direct:
		return routeIPv6Direct, nil
	default:
		return "", fmt.Errorf("route.ipv6 must be %q or %q, got %q", routeIPv6Block, routeIPv6Direct, raw)
	}
}

func blockIPv6(d *conf.Doc) bool {
	v, _ := parseRouteIPv6(d.Str("route.ipv6", "")) // validated at startup
	return v == routeIPv6Block
}

func parseIPv4ConfigAddr(key, raw, def string) (netip.Addr, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		raw = def
	}
	addr, err := netip.ParseAddr(raw)
	if err != nil || !addr.Is4() {
		return netip.Addr{}, fmt.Errorf("%s must be an IPv4 address, got %q", key, raw)
	}
	return addr, nil
}

const (
	yamabikoTransportUDP         = "udp"
	yamabikoTransportTCP         = "tcp"
	yamabikoTransportAutoTCP     = "auto"
	yamabikoTransportFakeTCP     = "faketcp"
	yamabikoTransportFakeTCPAuto = "faketcp-auto"
)

func parseYamabikoTransport(raw string) (string, error) {
	tp := strings.ToLower(strings.TrimSpace(raw))
	if tp == "" {
		tp = yamabikoTransportUDP
	}
	switch tp {
	case yamabikoTransportUDP, yamabikoTransportTCP, yamabikoTransportAutoTCP, yamabikoTransportFakeTCP, yamabikoTransportFakeTCPAuto:
		return tp, nil
	default:
		return "", fmt.Errorf("invalid transport %q (want udp, tcp, auto, faketcp, or faketcp-auto)", raw)
	}
}

func relayTransportForYamabiko(tp string) string {
	switch tp {
	case yamabikoTransportFakeTCP:
		return "faketcp"
	case yamabikoTransportFakeTCPAuto:
		return "auto"
	default:
		return "udp"
	}
}

// findConfig looks for yamabiko.toml in the cwd, then /etc/tsubasa.
func findConfig() string {
	for _, p := range []string{"yamabiko.toml", "/etc/tsubasa/yamabiko.toml"} {
		if _, err := os.Stat(p); err == nil {
			return p
		}
	}
	return ""
}
