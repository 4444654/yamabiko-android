// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// Package traffic is the day's ledger: how many bytes went where, hour by
// hour and host by host, and which way each of them went — through the tunnel
// or direct.
//
// The tunnel feeds it at the few points where bytes are actually moved (a
// stream connection, a direct dial, the raw packets of the tunnel itself) and
// the names desk tells it which address belongs to which name.
package traffic

import (
	"encoding/json"
	"net"
	"net/netip"
	"os"
	"sort"
	"strings"
	"sync"
	"time"
)

const (
	maxHosts  = 2048 // addresses remembered for the day
	maxNames  = 4096 // address → name entries remembered
	maxFlows  = 4096 // live flows remembered for app attribution
	maxApps   = 200  // application names in the day's ledger
	keepDays  = 7    // days kept besides today
	dayLayout = "2006-01-02"

	flowAskFor = 2 * time.Second // a flow without an answer is asked again no sooner
	flowLive   = 3 * time.Minute // a flow is asked about only this long after its last byte
)

// count is one bucket of traffic. DirectUp and DirectDown are the part of Up
// and Down that went outside the tunnel.
type count struct {
	Up         uint64 `json:"up"`
	Down       uint64 `json:"down"`
	DirectUp   uint64 `json:"direct_up,omitempty"`
	DirectDown uint64 `json:"direct_down,omitempty"`
}

func (c *count) add(route string, up, down uint64) {
	c.Up += up
	c.Down += down
	if route == RouteDirect {
		c.DirectUp += up
		c.DirectDown += down
	}
}

// Routes a byte count can be added under.
const (
	RouteProxy  = "proxy"
	RouteDirect = "direct"
)

// Hour is one hour of today.
type Hour struct {
	Hour       int    `json:"hour"`
	Up         uint64 `json:"up"`
	Down       uint64 `json:"down"`
	DirectUp   uint64 `json:"direct_up"`
	DirectDown uint64 `json:"direct_down"`
}

// Host is one destination, after addresses known to be the same name are
// merged. CN says an address of it is in the mainland-China direct set, so a
// rule that sent it direct would not break it.
type Host struct {
	Host       string `json:"host"`
	Label      string `json:"label,omitempty"`
	Up         uint64 `json:"up"`
	Down       uint64 `json:"down"`
	DirectUp   uint64 `json:"direct_up"`
	DirectDown uint64 `json:"direct_down"`
	CN         bool   `json:"cn,omitempty"`
}

// Day is one day's totals.
type Day struct {
	Day        string `json:"day"`
	Up         uint64 `json:"up"`
	Down       uint64 `json:"down"`
	DirectUp   uint64 `json:"direct_up"`
	DirectDown uint64 `json:"direct_down"`
}

// App is one application's part of today's traffic, as the system named the
// owner of the flows.
type App struct {
	App        string `json:"app"`
	Up         uint64 `json:"up"`
	Down       uint64 `json:"down"`
	DirectUp   uint64 `json:"direct_up,omitempty"`
	DirectDown uint64 `json:"direct_down,omitempty"`
}

// FlowID names one connection as the system sees it: the app's own socket
// (local) and the address it dialled (remote).
type FlowID struct {
	Proto  string `json:"proto"`
	Local  string `json:"local"`
	Remote string `json:"remote"`
}

// Snapshot is what the control plane hands the app: today's ledger.
type Snapshot struct {
	Day        string `json:"day"`
	Up         uint64 `json:"up"`
	Down       uint64 `json:"down"`
	DirectUp   uint64 `json:"direct_up"`
	DirectDown uint64 `json:"direct_down"`
	Hours      []Hour `json:"hours"`
	Hosts      []Host `json:"hosts"`
	Apps       []App  `json:"apps,omitempty"`
	Days       []Day  `json:"days"` // recent days, oldest first, today last
}

type hostCount struct {
	count
	seen time.Time
}

// flow is one connection while it is live, so that the system can be asked
// who owns it and its bytes go under that application.
type flow struct {
	id    FlowID
	route string
	up    uint64
	down  uint64
	app   string
	done  bool      // an answer came (or the flow is older than asking for)
	asked time.Time // when the system was last asked
	seen  time.Time // the last byte
}

// Meter is the ledger. Make one with New, feed it with Add and Learn, and ask
// Snapshot for what it holds.
type Meter struct {
	mu      sync.Mutex
	now     func() time.Time
	day     string
	hours   [24]count
	hosts   map[string]*hostCount // by address (text)
	history []Day                 // past days, oldest first
	names   map[string]string     // address → name
	labels  map[string]string     // address → who owns it ("Telegram Messenger Network · AS62014")
	cn      func(netip.Addr) bool

	tried map[string]bool   // addresses a whois lookup was already asked about
	flows map[FlowID]*flow  // live flows, for app attribution
	apps  map[string]*count // today's bytes by application name
}

// New makes an empty meter, on the wall clock.
func New() *Meter {
	return &Meter{
		now:    time.Now,
		hosts:  map[string]*hostCount{},
		names:  map[string]string{},
		labels: map[string]string{},
		tried:  map[string]bool{},
		flows:  map[FlowID]*flow{},
		apps:   map[string]*count{},
	}
}

// SetNow is for tests: the clock the day and hour come from.
func (m *Meter) SetNow(f func() time.Time) {
	m.mu.Lock()
	m.now = f
	m.mu.Unlock()
}

// SetChina says which addresses are in the mainland-China direct set, for the
// CN mark on a host.
func (m *Meter) SetChina(in func(netip.Addr) bool) {
	m.mu.Lock()
	m.cn = in
	m.mu.Unlock()
}

// Add counts bytes moved to host (an address, as dialled), by route.
func (m *Meter) Add(host, route string, up, down uint64) {
	if host == "" || (up == 0 && down == 0) {
		return
	}
	now := m.now()
	m.mu.Lock()
	defer m.mu.Unlock()
	m.rollLocked(now)
	m.hours[now.Hour()].add(route, up, down)
	h := m.hosts[host]
	if h == nil {
		if len(m.hosts) >= maxHosts {
			m.evictLocked()
		}
		h = &hostCount{}
		m.hosts[host] = h
	}
	h.add(route, up, down)
	h.seen = now
}

// Learn records that name resolved to addrs, so the addresses are shown under
// it. A name never replaces another already kept for the same address.
func (m *Meter) Learn(name string, addrs []netip.Addr) {
	name = strings.TrimSuffix(strings.TrimSpace(strings.ToLower(name)), ".")
	if name == "" {
		return
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	for _, a := range addrs {
		if !a.Is4() {
			continue
		}
		ip := a.Unmap().String()
		if old, ok := m.names[ip]; ok && old != "" {
			continue // first name wins: it is the one the app asked for
		}
		if len(m.names) >= maxNames {
			return
		}
		m.names[ip] = name
	}
}

// LearnSNI records the name a connection itself asked for (the TLS server
// name), which beats a DNS answer: it is what this very connection is to.
func (m *Meter) LearnSNI(ip, name string) {
	name = strings.TrimSuffix(strings.TrimSpace(strings.ToLower(name)), ".")
	if name == "" || ip == "" {
		return
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if len(m.names) >= maxNames {
		return
	}
	m.names[ip] = name
}

// SetLabel records who owns an address ("Telegram Messenger Network · AS62014").
func (m *Meter) SetLabel(ip, label string) {
	label = strings.TrimSpace(label)
	if ip == "" || label == "" {
		return
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if _, ok := m.labels[ip]; !ok && len(m.labels) >= maxHosts {
		return
	}
	m.labels[ip] = label
}

// Unlabeled returns up to limit addresses seen today that have neither a name
// nor a label, once each: the ones a whois lookup can still explain.
func (m *Meter) Unlabeled(limit int) []string {
	m.mu.Lock()
	defer m.mu.Unlock()
	var out []string
	for ip, h := range m.hosts {
		if h.Up+h.Down == 0 || m.names[ip] != "" || m.labels[ip] != "" || m.tried[ip] {
			continue
		}
		a, err := netip.ParseAddr(ip)
		if err != nil || !a.IsGlobalUnicast() || a.IsPrivate() {
			continue
		}
		m.tried[ip] = true
		out = append(out, ip)
		if len(out) >= limit {
			break
		}
	}
	return out
}

// AddFlow counts bytes of one connection — proto, the app's own socket, the
// address it dialled — so that the system can later say which application
// owns it and the bytes settle under that name.
func (m *Meter) AddFlow(proto, local, remote, route string, up, down uint64) {
	if proto == "" || local == "" || remote == "" || (up == 0 && down == 0) {
		return
	}
	now := m.now()
	m.mu.Lock()
	defer m.mu.Unlock()
	m.rollLocked(now)
	id := FlowID{Proto: proto, Local: local, Remote: remote}
	f := m.flows[id]
	if f == nil {
		if len(m.flows) >= maxFlows {
			m.evictFlowLocked()
		}
		f = &flow{id: id, route: route}
		m.flows[id] = f
	}
	f.up += up
	f.down += down
	f.seen = now
	if f.app != "" {
		m.appAddLocked(f.app, route, up, down)
	}
}

// Pending returns the flows still without an answer, for the system to name
// their owner: at most limit, each asked about at most every flowAskFor.
func (m *Meter) Pending(limit int) []FlowID {
	now := m.now()
	m.mu.Lock()
	defer m.mu.Unlock()
	out := make([]FlowID, 0, limit)
	for _, f := range m.flows {
		if f.done || now.Sub(f.seen) > flowLive || now.Sub(f.asked) < flowAskFor {
			continue
		}
		f.asked = now
		out = append(out, f.id)
		if len(out) >= limit {
			break
		}
	}
	return out
}

// Resolve says who owns a flow. app is the application's name, or "" when the
// system could not say; either way the flow is not asked about again.
func (m *Meter) Resolve(proto, local, remote, app string) {
	m.mu.Lock()
	defer m.mu.Unlock()
	f := m.flows[FlowID{Proto: proto, Local: local, Remote: remote}]
	if f == nil || f.done {
		return
	}
	f.done = true
	if app == "" {
		return
	}
	f.app = app
	m.appAddLocked(app, f.route, f.up, f.down)
}

func (m *Meter) appAddLocked(app, route string, up, down uint64) {
	c := m.apps[app]
	if c == nil {
		if len(m.apps) >= maxApps {
			return
		}
		c = &count{}
		m.apps[app] = c
	}
	c.add(route, up, down)
}

// Flow is one connection of the ledger as the connections page shows it: who
// owns it, where to, which way and how many bytes so far.
type Flow struct {
	Proto  string `json:"proto"`
	Local  string `json:"local"`
	Remote string `json:"remote"`
	Route  string `json:"route"`
	App    string `json:"app,omitempty"`
	Host   string `json:"host,omitempty"` // the destination's name, where the ledger knows it
	Up     uint64 `json:"up"`
	Down   uint64 `json:"down"`
	SeenMS int64  `json:"seen_ms"` // milliseconds since the last byte
}

// Flows returns the live connections, the most recently seen first. A flow
// that has carried nothing for flowLive is left out: the table keeps it only
// while it is being counted.
func (m *Meter) Flows() []Flow {
	now := m.now()
	m.mu.Lock()
	defer m.mu.Unlock()
	out := make([]Flow, 0, len(m.flows))
	for id, f := range m.flows {
		if now.Sub(f.seen) > flowLive {
			continue
		}
		fl := Flow{Proto: id.Proto, Local: id.Local, Remote: id.Remote, Route: f.route, App: f.app,
			Up: f.up, Down: f.down, SeenMS: now.Sub(f.seen).Milliseconds()}
		host := id.Remote
		if h, _, err := net.SplitHostPort(id.Remote); err == nil {
			host = h
		}
		fl.Host = m.names[host]
		out = append(out, fl)
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].SeenMS != out[j].SeenMS {
			return out[i].SeenMS < out[j].SeenMS
		}
		return out[i].Remote < out[j].Remote
	})
	return out
}

// evictFlowLocked drops the least recently seen flow when the flow table is full.
func (m *Meter) evictFlowLocked() {
	var oldest FlowID
	var at time.Time
	first := true
	for k, f := range m.flows {
		if first || f.seen.Before(at) {
			oldest, at, first = k, f.seen, false
		}
	}
	if !first {
		delete(m.flows, oldest)
	}
}

// evictLocked drops the least recently seen address when the table is full.
func (m *Meter) evictLocked() {
	var oldest string
	var at time.Time
	for k, h := range m.hosts {
		if oldest == "" || h.seen.Before(at) {
			oldest, at = k, h.seen
		}
	}
	if oldest != "" {
		delete(m.hosts, oldest)
	}
}

// rollLocked moves the ledger to now's day when it is another one: today
// becomes a past day, the hours and the addresses start empty.
func (m *Meter) rollLocked(now time.Time) {
	d := now.Format(dayLayout)
	if m.day == "" {
		m.day = d
		return
	}
	if d == m.day {
		return
	}
	var today Day
	today.Day = m.day
	for _, h := range m.hours {
		today.Up += h.Up
		today.Down += h.Down
		today.DirectUp += h.DirectUp
		today.DirectDown += h.DirectDown
	}
	m.history = append(m.history, today)
	if len(m.history) > keepDays {
		m.history = m.history[len(m.history)-keepDays:]
	}
	m.day = d
	m.hours = [24]count{}
	m.hosts = map[string]*hostCount{}
	m.flows = map[FlowID]*flow{}
	m.apps = map[string]*count{}
}

// Snapshot is the ledger as the app reads it.
func (m *Meter) Snapshot() Snapshot {
	m.mu.Lock()
	defer m.mu.Unlock()
	now := m.now()
	m.rollLocked(now)
	s := Snapshot{Day: m.day}
	for i := range m.hours {
		h := m.hours[i]
		s.Hours = append(s.Hours, Hour{
			Hour: i, Up: h.Up, Down: h.Down,
			DirectUp: h.DirectUp, DirectDown: h.DirectDown,
		})
		s.Up += h.Up
		s.Down += h.Down
		s.DirectUp += h.DirectUp
		s.DirectDown += h.DirectDown
	}
	agg := map[string]*Host{}
	for ip, hc := range m.hosts {
		name := ip
		if n := m.names[ip]; n != "" {
			name = n
		}
		h := agg[name]
		if h == nil {
			h = &Host{Host: name}
			agg[name] = h
		}
		h.Up += hc.Up
		h.Down += hc.Down
		h.DirectUp += hc.DirectUp
		h.DirectDown += hc.DirectDown
		if !h.CN && m.cn != nil {
			if a, err := netip.ParseAddr(ip); err == nil {
				h.CN = m.cn(a)
			}
		}
	}
	for name, h := range agg {
		if _, err := netip.ParseAddr(name); err == nil {
			h.Label = m.labels[name]
		}
		if h.Up+h.Down > 0 {
			s.Hosts = append(s.Hosts, *h)
		}
	}
	sort.Slice(s.Hosts, func(i, j int) bool {
		ti := s.Hosts[i].Up + s.Hosts[i].Down
		tj := s.Hosts[j].Up + s.Hosts[j].Down
		if ti != tj {
			return ti > tj
		}
		return s.Hosts[i].Host < s.Hosts[j].Host
	})
	if len(s.Hosts) > 200 {
		s.Hosts = s.Hosts[:200]
	}
	for name, c := range m.apps {
		if c.Up+c.Down == 0 {
			continue
		}
		s.Apps = append(s.Apps, App{App: name, Up: c.Up, Down: c.Down, DirectUp: c.DirectUp, DirectDown: c.DirectDown})
	}
	sort.Slice(s.Apps, func(i, j int) bool {
		ti := s.Apps[i].Up + s.Apps[i].Down
		tj := s.Apps[j].Up + s.Apps[j].Down
		if ti != tj {
			return ti > tj
		}
		return s.Apps[i].App < s.Apps[j].App
	})
	if len(s.Apps) > 60 {
		s.Apps = s.Apps[:60]
	}
	s.Days = append(s.Days, m.history...)
	s.Days = append(s.Days, Day{
		Day: m.day, Up: s.Up, Down: s.Down,
		DirectUp: s.DirectUp, DirectDown: s.DirectDown,
	})
	return s
}

type saved struct {
	Day     string                `json:"day"`
	Hours   [24]count             `json:"hours"`
	Hosts   map[string]*hostCount `json:"hosts"`
	Names   map[string]string     `json:"names"`
	Labels  map[string]string     `json:"labels,omitempty"`
	Apps    map[string]*count     `json:"apps,omitempty"`
	History []Day                 `json:"history"`
}

// Save writes the ledger to path (atomically: beside it, then renamed).
func (m *Meter) Save(path string) error {
	m.mu.Lock()
	m.rollLocked(m.now())
	st := saved{Day: m.day, Hours: m.hours, Hosts: m.hosts, Names: m.names, Labels: m.labels, Apps: m.apps, History: m.history}
	m.mu.Unlock()
	b, err := json.Marshal(st)
	if err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, b, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

// Load reads a ledger written by Save; a missing or unreadable file leaves
// the meter empty.
func (m *Meter) Load(path string) error {
	b, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	var st saved
	if err := json.Unmarshal(b, &st); err != nil {
		return err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if st.Day != "" {
		m.day = st.Day
	}
	m.hours = st.Hours
	if st.Hosts != nil {
		m.hosts = st.Hosts
	}
	if st.Names != nil {
		m.names = st.Names
	}
	if st.Labels != nil {
		m.labels = st.Labels
	}
	if st.Apps != nil {
		m.apps = st.Apps
	}
	m.history = st.History
	m.rollLocked(m.now())
	return nil
}
