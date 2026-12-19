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
	"net/netip"
	"os"
	"sort"
	"strings"
	"sync"
	"time"
)

const (
	maxHosts  = 2048  // addresses remembered for the day
	maxNames  = 4096  // address → name entries remembered
	keepDays  = 7     // days kept besides today
	dayLayout = "2006-01-02"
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

// Snapshot is what the control plane hands the app: today's ledger.
type Snapshot struct {
	Day        string `json:"day"`
	Up         uint64 `json:"up"`
	Down       uint64 `json:"down"`
	DirectUp   uint64 `json:"direct_up"`
	DirectDown uint64 `json:"direct_down"`
	Hours      []Hour `json:"hours"`
	Hosts      []Host `json:"hosts"`
	Days       []Day  `json:"days"` // recent days, oldest first, today last
}

type hostCount struct {
	count
	seen time.Time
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
	cn      func(netip.Addr) bool
}

// New makes an empty meter, on the wall clock.
func New() *Meter {
	return &Meter{
		now:   time.Now,
		hosts: map[string]*hostCount{},
		names: map[string]string{},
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
	for _, h := range agg {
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
	History []Day                 `json:"history"`
}

// Save writes the ledger to path (atomically: beside it, then renamed).
func (m *Meter) Save(path string) error {
	m.mu.Lock()
	m.rollLocked(m.now())
	st := saved{Day: m.day, Hours: m.hours, Hosts: m.hosts, Names: m.names, History: m.history}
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
	m.history = st.History
	m.rollLocked(m.now())
	return nil
}
