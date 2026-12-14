// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package main

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net"
	"slices"
	"sync"
	"time"

	"github.com/AFK-in-RL/tsubasa/link"
	"github.com/AFK-in-RL/tsubasa/relay"
)

// liveClient is the tunnel the rest of yamabiko talks to, and what moves it
// to another exit or node without a restart. The move is made before
// anything is broken: a client for the new one is built beside the one in
// use, on its own port of the shared device (relay.TunMux), and becomes the
// active one only when its session is up -- until then nothing changes, and
// if it does not come up nothing has. The connections under way stay with
// the old client, which is stopped once they have gone quiet (a minute with
// nothing either way, and no stream open on it) or after ten minutes; new
// connections go to the new one. Names, the routes outside the tunnel, and
// DNS stay as they are throughout.
type liveClient struct {
	ctx   context.Context
	mux   *relay.TunMux
	names []string // the exits or the nodes, in the config's order
	nodes bool     // names are nodes: each its own password and transport
	// build makes the client for a name on a port; offset is the index in
	// names its server 0 is (exits go in rotated order).
	build func(name string, port *relay.TunPort) (t relay.Transport, offset int, err error)

	moveMu sync.Mutex // one move at a time
	mu     sync.Mutex
	cur    *liveRun
	old    []*liveRun // moved from, finishing their connections
}

type liveRun struct {
	t      relay.Transport
	port   *relay.TunPort
	cancel context.CancelFunc
	name   string
	offset int
	since  time.Time
}

// moveResult is what a move did, for the panel.
type moveResult struct {
	From    string `json:"from"`
	To      string `json:"to"`
	TookMS  int64  `json:"took_ms"`          // from asking to the new session being up
	Carried int    `json:"carried"`          // connections finishing on the old one
	RTTMS   int64  `json:"rtt_ms,omitempty"` // the new exit's round trip, once measured
	Node    bool   `json:"node"`             // a node: the config's `active` follows it
	Already bool   `json:"already"`          // it was the one in use
}

var errUnknownTarget = errors.New("not an exit or node of this run")

// mover is a tunnel that can move to another exit or node by name.
type mover interface {
	Move(name string) (moveResult, error)
}

var (
	liveStartTimeout = 20 * time.Second
	liveQuiet        = time.Minute
	liveMaxLinger    = 10 * time.Minute
	liveRetireCheck  = 5 * time.Second
)

func newLiveClient(ctx context.Context, mux *relay.TunMux, names []string, nodes bool, first relay.Transport, port *relay.TunPort, cancel context.CancelFunc, firstName string) *liveClient {
	return &liveClient{ctx: ctx, mux: mux, names: names, nodes: nodes,
		cur: &liveRun{t: first, port: port, cancel: cancel, name: firstName, offset: max(0, slices.Index(names, firstName)), since: time.Now()}}
}

func (l *liveClient) run() *liveRun {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.cur
}

// Move makes name the exit or node in use.
func (l *liveClient) Move(name string) (moveResult, error) {
	if !slices.Contains(l.names, name) || l.build == nil {
		return moveResult{}, errUnknownTarget
	}
	l.moveMu.Lock()
	defer l.moveMu.Unlock()
	old := l.run()
	res := moveResult{From: old.name, To: name, Node: l.nodes}
	if old.name == name {
		res.Already = true
		return res, nil
	}
	start := time.Now()
	port := l.mux.Port()
	t, offset, err := l.build(name, port)
	if err != nil {
		l.mux.Retire(port)
		return res, fmt.Errorf("%s: %w; still on %s", name, err, old.name)
	}
	cctx, cancel := context.WithCancel(l.ctx)
	errc := make(chan error, 1)
	go func() { errc <- t.Start(cctx) }()
	select {
	case err = <-errc:
	case <-time.After(liveStartTimeout):
		err = fmt.Errorf("no session in %v", liveStartTimeout)
	}
	if err != nil {
		cancel()
		l.mux.Retire(port)
		log.Printf("yamabiko: could not reach %q (%v); still on %q", name, err, old.name)
		return res, fmt.Errorf("could not reach %s (%v); still on %s", name, err, old.name)
	}
	l.mux.Activate(port)
	l.mu.Lock()
	l.cur = &liveRun{t: t, port: port, cancel: cancel, name: name, offset: offset, since: time.Now()}
	l.old = append(l.old, old)
	l.mu.Unlock()
	res.TookMS = time.Since(start).Milliseconds()
	res.Carried = l.underWay(old)
	res.RTTMS = t.Stats().MinRTT.Milliseconds()
	log.Printf("yamabiko: moved to %q in %v; %d connection(s) under way finish on %q", name, time.Since(start).Round(time.Millisecond), res.Carried, old.name)
	go l.retire(old)
	return res, nil
}

// retire stops a client moved from once its connections have gone quiet.
func (l *liveClient) retire(r *liveRun) {
	tick := time.NewTicker(liveRetireCheck)
	defer tick.Stop()
	deadline := time.Now().Add(liveMaxLinger)
	for {
		select {
		case <-l.ctx.Done():
			return
		case <-tick.C:
		}
		open := 0
		if s, ok := r.t.(interface{ StreamsOpen() int }); ok {
			open = s.StreamsOpen()
		}
		if (r.port.Quiet(liveQuiet) && open == 0) || time.Now().After(deadline) {
			left := l.mux.Flows(r.port)
			l.mux.Retire(r.port)
			r.cancel()
			l.mu.Lock()
			l.old = slices.DeleteFunc(l.old, func(o *liveRun) bool { return o == r })
			l.mu.Unlock()
			log.Printf("yamabiko: %q stopped; %d quiet connection(s) of it go on %q if they wake", r.name, left, l.run().name)
			return
		}
	}
}

// Finishing says which clients moved from are still carrying connections.
func (l *liveClient) Finishing() []map[string]any {
	l.mu.Lock()
	old := slices.Clone(l.old)
	l.mu.Unlock()
	out := make([]map[string]any, 0, len(old))
	for _, r := range old {
		out = append(out, map[string]any{"name": r.name, "connections": l.underWay(r)})
	}
	return out
}

// underWay is how many connections r still carries: the flows the adapter
// gave it as packets, and the streams open on it. TCP that ends here and is
// opened by the exit (streams.tcp) is a stream and no flow, so the flows
// alone would call a run with downloads on it idle.
func (l *liveClient) underWay(r *liveRun) int {
	n := l.mux.Flows(r.port)
	if s, ok := r.t.(interface{ StreamsOpen() int }); ok {
		n += s.StreamsOpen()
	}
	return n
}

// ActiveName is the exit or node in use.
func (l *liveClient) ActiveName() string { return l.run().name }

// relay.Transport, for the control plane and metrics: the active client's.
func (l *liveClient) Start(context.Context) error {
	return errors.New("yamabiko: liveClient starts its clients itself")
}
func (l *liveClient) Stats() relay.Stats     { return l.run().t.Stats() }
func (l *liveClient) Hops() []link.HopStatus { return l.run().t.Hops() }
func (l *liveClient) ServerCount() int       { return len(l.names) }

func (l *liveClient) ActiveServer() int {
	r := l.run()
	if l.nodes || len(l.names) == 0 {
		return slices.Index(l.names, r.name)
	}
	return (r.offset + r.t.ActiveServer()) % len(l.names)
}

// SwitchTo moves to exit i.
func (l *liveClient) SwitchTo(i int) error {
	if i < 0 || i >= len(l.names) {
		return fmt.Errorf("exit index %d out of range", i)
	}
	_, err := l.Move(l.names[i])
	return err
}

func (l *liveClient) Paths() []link.PathStat {
	if p, ok := l.run().t.(interface{ Paths() []link.PathStat }); ok {
		return p.Paths()
	}
	return nil
}

// Streams go on the active client.
func (l *liveClient) StreamsAvailable() bool {
	so, ok := l.run().t.(streamOpener)
	return ok && so.StreamsAvailable()
}

func (l *liveClient) OpenStream(addr string) (net.Conn, error) {
	if so, ok := l.run().t.(streamOpener); ok {
		return so.OpenStream(addr)
	}
	return nil, relay.ErrNoStreams
}

func (l *liveClient) DatagramsAvailable() bool {
	do, ok := l.run().t.(datagramOpener)
	return ok && do.DatagramsAvailable()
}

func (l *liveClient) OpenUDP(addr string) (relay.DatagramFlow, error) {
	if do, ok := l.run().t.(datagramOpener); ok {
		return do.OpenUDP(addr)
	}
	return nil, relay.ErrNoStreams
}
