// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package names

import (
	"context"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"sync"
	"time"
)

// Resolver asks a DNS question and returns the answer to it.
type Resolver interface {
	Exchange(ctx context.Context, msg []byte) ([]byte, error)
}

// UDPResolver asks servers over UDP, each question from a socket of its own.
// The first server is asked at once and each next one Stagger later, while no
// answer has come; the first answer that is one to the question is returned.
type UDPResolver struct {
	Servers []netip.AddrPort
	// Dial opens the socket to a server. A dialer bound to the physical
	// interface keeps the question outside the tunnel; a plain one lets the
	// system route it, which for an address abroad is through the tunnel.
	Dial    func(ctx context.Context, network, address string) (net.Conn, error)
	Stagger time.Duration // 0: 400 ms

	ports sync.Map // local port -> struct{}: the sockets open just now
}

// Owns reports whether a local UDP port is one of this resolver's open sockets.
// The desk uses it to tell its own questions, coming back to it through the
// adapter, from an application's.
func (r *UDPResolver) Owns(port uint16) bool {
	_, ok := r.ports.Load(port)
	return ok
}

var errNoServers = errors.New("names: no resolver configured")

// Exchange sends msg and returns the first reply that answers it: one with the
// same ID and the same question.
func (r *UDPResolver) Exchange(ctx context.Context, msg []byte) ([]byte, error) {
	if len(r.Servers) == 0 {
		return nil, errNoServers
	}
	id, q, ok := parseQuery(msg)
	if !ok {
		return nil, errors.New("names: not a query")
	}
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	type result struct {
		resp []byte
		err  error
	}
	results := make(chan result, len(r.Servers))
	ask := func(server netip.AddrPort) {
		resp, err := r.askOne(ctx, server, msg, id, q)
		results <- result{resp, err}
	}
	stagger := r.Stagger
	if stagger <= 0 {
		stagger = 400 * time.Millisecond
	}
	next := time.NewTimer(0)
	defer next.Stop()
	asked, pending := 0, 0
	var firstErr error
	for {
		select {
		case <-next.C:
			if asked < len(r.Servers) {
				go ask(r.Servers[asked])
				asked++
				pending++
				next.Reset(stagger)
			}
		case res := <-results:
			pending--
			if res.err == nil {
				return res.resp, nil
			}
			if firstErr == nil {
				firstErr = res.err
			}
			if asked == len(r.Servers) && pending == 0 {
				return nil, firstErr
			}
			if pending == 0 { // nobody left to wait for: ask the next now
				next.Reset(0)
			}
		case <-ctx.Done():
			if firstErr != nil {
				return nil, firstErr
			}
			return nil, ctx.Err()
		}
	}
}

func (r *UDPResolver) askOne(ctx context.Context, server netip.AddrPort, msg []byte, id uint16, q question) ([]byte, error) {
	dial := r.Dial
	if dial == nil {
		dial = (&net.Dialer{}).DialContext
	}
	conn, err := dial(ctx, "udp4", server.String())
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	if la, ok := conn.LocalAddr().(*net.UDPAddr); ok {
		port := uint16(la.Port)
		r.ports.Store(port, struct{}{})
		defer r.ports.Delete(port)
	}
	stop := context.AfterFunc(ctx, func() { _ = conn.SetDeadline(time.Now()) })
	defer stop()
	if _, err := conn.Write(msg); err != nil {
		return nil, err
	}
	buf := make([]byte, 4096)
	for {
		n, err := conn.Read(buf)
		if err != nil {
			if ctx.Err() != nil {
				return nil, fmt.Errorf("names: no answer from %v", server)
			}
			return nil, err
		}
		rid, rq, _, _, _, ok := parseResponse(buf[:n])
		if ok && rid == id && rq.Name == q.Name && rq.Type == q.Type && rq.Class == q.Class {
			return append([]byte(nil), buf[:n]...), nil
		}
		// Something else on the port: not an answer to this. Keep waiting.
	}
}
