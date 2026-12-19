// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"net"
	"net/netip"

	"github.com/AFK-in-RL/yamabiko/internal/netstack"
	"github.com/AFK-in-RL/yamabiko/internal/traffic"
)

// hostOnly gives the address part of "addr:port".
func hostOnly(addr string) string {
	if h, _, err := net.SplitHostPort(addr); err == nil {
		return h
	}
	return addr
}

// meterConn counts one connection's bytes as they move: what is read came
// down, what is written went up.
type meterConn struct {
	net.Conn
	m     *traffic.Meter
	host  string
	route string
}

func (c *meterConn) Read(p []byte) (int, error) {
	n, err := c.Conn.Read(p)
	if n > 0 {
		c.m.Add(c.host, c.route, 0, uint64(n))
	}
	return n, err
}

func (c *meterConn) Write(p []byte) (int, error) {
	n, err := c.Conn.Write(p)
	if n > 0 {
		c.m.Add(c.host, c.route, uint64(n), 0)
	}
	return n, err
}

// meterDialer opens the connections that go outside the tunnel (the direct
// engine's) and counts them as they move.
type meterDialer struct {
	dialer netstack.Dialer
	m      *traffic.Meter
}

func (d *meterDialer) DialContext(ctx context.Context, network, addr string) (net.Conn, error) {
	c, err := d.dialer.DialContext(ctx, network, addr)
	if err != nil {
		return nil, err
	}
	return &meterConn{Conn: c, m: d.m, host: hostOnly(addr), route: traffic.RouteDirect}, nil
}

// ipv4Ends reads an IPv4 packet's source and destination addresses.
func ipv4Ends(pkt []byte) (src, dst string, ok bool) {
	if len(pkt) < 20 || pkt[0]>>4 != 4 {
		return "", "", false
	}
	src = netip.AddrFrom4([4]byte{pkt[12], pkt[13], pkt[14], pkt[15]}).String()
	dst = netip.AddrFrom4([4]byte{pkt[16], pkt[17], pkt[18], pkt[19]}).String()
	return src, dst, true
}
