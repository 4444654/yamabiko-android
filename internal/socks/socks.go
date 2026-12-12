// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// Package socks is a local inbound proxy: a combined SOCKS5 and HTTP-CONNECT
// server on one port. It is the "system proxy" mode — apps that speak SOCKS/HTTP
// proxy (browsers, most tools) point here, no TUN or admin needed. Each accepted
// connection's target is opened through a Dialer (which routes it via tsubasa)
// and the two streams are spliced.
//
// v1 handles TCP CONNECT for both protocols (covers HTTPS and any SOCKS5 TCP
// client); SOCKS5 UDP-ASSOCIATE and plain (non-CONNECT) HTTP forwarding are not
// implemented yet.
package socks

import (
	"bufio"
	"context"
	"fmt"
	"io"
	"net"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	maxHTTPRequestLine = 8 << 10
	maxHTTPHeaders     = 64 << 10
	handshakeTimeout   = 10 * time.Second
)

var errHTTPLineTooLong = fmt.Errorf("socks: HTTP line too long")

// Dialer opens the outbound connection for a proxied target. The production
// dialer routes it through the tsubasa tunnel; tests inject a fake.
type Dialer interface {
	DialContext(ctx context.Context, network, address string) (net.Conn, error)
}

// Server accepts SOCKS5 / HTTP-CONNECT clients and proxies them via Dialer.
type Server struct {
	ln     net.Listener
	dialer Dialer
	dialTO time.Duration
}

// NewServer builds an inbound on ln, dialing targets via d.
func NewServer(ln net.Listener, d Dialer) *Server {
	return &Server{ln: ln, dialer: d, dialTO: handshakeTimeout}
}

// Run accepts connections until ctx is cancelled.
func (s *Server) Run(ctx context.Context) error {
	runCtx, cancel := context.WithCancel(ctx)
	var handlers sync.WaitGroup
	defer func() {
		cancel()
		handlers.Wait()
	}()
	stopCancel := context.AfterFunc(runCtx, func() { _ = s.ln.Close() })
	defer stopCancel()
	for {
		c, err := s.ln.Accept()
		if err != nil {
			if runCtx.Err() != nil {
				return nil
			}
			return err
		}
		if !isLoopbackPeer(c.RemoteAddr()) {
			_ = c.Close() // this is an unauthenticated local proxy, never an open proxy
			continue
		}
		handlers.Add(1)
		go func(conn net.Conn) {
			defer handlers.Done()
			s.handle(runCtx, conn)
		}(c)
	}
}

func (s *Server) handle(ctx context.Context, c net.Conn) {
	defer c.Close()
	stopCancel := context.AfterFunc(ctx, func() { _ = c.Close() })
	defer stopCancel()
	if err := c.SetDeadline(time.Now().Add(handshakeTimeout)); err != nil {
		return
	}
	br := bufio.NewReader(c)
	first, err := br.Peek(1)
	if err != nil {
		return
	}
	switch first[0] {
	case 0x05: // SOCKS5
		s.handleSocks5(ctx, c, br)
	default: // assume HTTP
		s.handleHTTP(ctx, c, br)
	}
}

// --- SOCKS5 (RFC 1928) ---

func (s *Server) handleSocks5(ctx context.Context, c net.Conn, br *bufio.Reader) {
	// Greeting: ver, nmethods, methods[nmethods]. We accept "no auth".
	hdr := make([]byte, 2)
	if _, err := io.ReadFull(br, hdr); err != nil || hdr[0] != 0x05 {
		return
	}
	methods := make([]byte, int(hdr[1]))
	if _, err := io.ReadFull(br, methods); err != nil {
		return
	}
	hasNoAuth := false
	for _, m := range methods {
		if m == 0x00 {
			hasNoAuth = true
			break
		}
	}
	if !hasNoAuth {
		_, _ = c.Write([]byte{0x05, 0xFF}) // no acceptable methods
		return
	}
	if _, err := c.Write([]byte{0x05, 0x00}); err != nil { // no authentication
		return
	}

	// Request: ver, cmd, rsv, atyp, addr, port.
	req := make([]byte, 4)
	if _, err := io.ReadFull(br, req); err != nil || req[0] != 0x05 {
		return
	}
	if req[1] != 0x01 { // only CONNECT
		_, _ = c.Write([]byte{0x05, 0x07, 0x00, 0x01, 0, 0, 0, 0, 0, 0}) // command not supported
		return
	}
	host, err := readSocksAddr(br, req[3])
	if err != nil {
		_, _ = c.Write([]byte{0x05, 0x08, 0x00, 0x01, 0, 0, 0, 0, 0, 0}) // addr type not supported
		return
	}
	portBuf := make([]byte, 2)
	if _, err := io.ReadFull(br, portBuf); err != nil {
		return
	}
	port := int(portBuf[0])<<8 | int(portBuf[1])
	if host == "" || port == 0 {
		_, _ = c.Write([]byte{0x05, 0x08, 0x00, 0x01, 0, 0, 0, 0, 0, 0})
		return
	}
	target := net.JoinHostPort(host, strconv.Itoa(port))

	remote, err := s.dial(ctx, target)
	if err != nil {
		_, _ = c.Write([]byte{0x05, 0x05, 0x00, 0x01, 0, 0, 0, 0, 0, 0}) // connection refused
		return
	}
	defer remote.Close()
	stopRemote := context.AfterFunc(ctx, func() { _ = remote.Close() })
	defer stopRemote()
	// Success, bound address 0.0.0.0:0 (clients ignore it for CONNECT).
	if _, err := c.Write([]byte{0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0}); err != nil {
		return
	}
	if err := c.SetDeadline(time.Time{}); err != nil {
		return
	}
	splice(clientRW{br, c}, remote)
}

// readSocksAddr reads the address part for the given atyp.
func readSocksAddr(br *bufio.Reader, atyp byte) (string, error) {
	switch atyp {
	case 0x01: // IPv4
		b := make([]byte, 4)
		if _, err := io.ReadFull(br, b); err != nil {
			return "", err
		}
		return net.IP(b).String(), nil
	case 0x04: // IPv6
		b := make([]byte, 16)
		if _, err := io.ReadFull(br, b); err != nil {
			return "", err
		}
		return net.IP(b).String(), nil
	case 0x03: // domain
		l, err := br.ReadByte()
		if err != nil {
			return "", err
		}
		if l == 0 {
			return "", fmt.Errorf("socks: empty domain")
		}
		b := make([]byte, int(l))
		if _, err := io.ReadFull(br, b); err != nil {
			return "", err
		}
		return string(b), nil
	default:
		return "", fmt.Errorf("socks: bad atyp %d", atyp)
	}
}

// --- HTTP CONNECT ---

func (s *Server) handleHTTP(ctx context.Context, c net.Conn, br *bufio.Reader) {
	line, err := readHTTPLimitedLine(br, maxHTTPRequestLine)
	if err != nil {
		if err == errHTTPLineTooLong {
			_, _ = c.Write([]byte("HTTP/1.1 431 Request Header Fields Too Large\r\n\r\n"))
		}
		return
	}
	parts := strings.Fields(strings.TrimSpace(line))
	if len(parts) != 3 || !strings.EqualFold(parts[0], "CONNECT") ||
		(parts[2] != "HTTP/1.0" && parts[2] != "HTTP/1.1") {
		_, _ = c.Write([]byte("HTTP/1.1 501 Not Implemented\r\n\r\n"))
		return
	}
	target := parts[1] // host:port
	if !strings.Contains(target, ":") {
		target += ":443"
	}
	host, port, err := net.SplitHostPort(target)
	if err != nil || strings.TrimSpace(host) == "" {
		_, _ = c.Write([]byte("HTTP/1.1 400 Bad Request\r\n\r\n"))
		return
	}
	portNumber, err := strconv.Atoi(port)
	if err != nil || portNumber <= 0 || portNumber > 0xffff {
		_, _ = c.Write([]byte("HTTP/1.1 400 Bad Request\r\n\r\n"))
		return
	}
	// Drain the remaining request headers.
	remaining := maxHTTPHeaders
	for {
		h, err := readHTTPLimitedLine(br, remaining)
		if err != nil {
			if err == errHTTPLineTooLong {
				_, _ = c.Write([]byte("HTTP/1.1 431 Request Header Fields Too Large\r\n\r\n"))
			}
			return
		}
		remaining -= len(h)
		if strings.TrimSpace(h) == "" {
			break
		}
	}
	remote, err := s.dial(ctx, target)
	if err != nil {
		_, _ = c.Write([]byte("HTTP/1.1 502 Bad Gateway\r\n\r\n"))
		return
	}
	defer remote.Close()
	stopRemote := context.AfterFunc(ctx, func() { _ = remote.Close() })
	defer stopRemote()
	if _, err := c.Write([]byte("HTTP/1.1 200 Connection established\r\n\r\n")); err != nil {
		return
	}
	if err := c.SetDeadline(time.Time{}); err != nil {
		return
	}
	splice(clientRW{br, c}, remote)
}

func isLoopbackPeer(addr net.Addr) bool {
	tcp, ok := addr.(*net.TCPAddr)
	return ok && tcp.IP.IsLoopback()
}

func readHTTPLimitedLine(br *bufio.Reader, max int) (string, error) {
	if max <= 0 {
		return "", errHTTPLineTooLong
	}
	var out []byte
	for {
		part, more, err := br.ReadLine()
		if err != nil {
			return "", err
		}
		if len(out)+len(part) > max {
			return "", errHTTPLineTooLong
		}
		out = append(out, part...)
		if !more {
			return string(out), nil
		}
	}
}

func (s *Server) dial(ctx context.Context, target string) (net.Conn, error) {
	dctx, cancel := context.WithTimeout(ctx, s.dialTO)
	defer cancel()
	return s.dialer.DialContext(dctx, "tcp", target)
}

// clientRW reads from a bufio.Reader (so bytes buffered during the handshake are
// not lost) and writes to the underlying conn.
type clientRW struct {
	r *bufio.Reader
	c net.Conn
}

func (rw clientRW) Read(p []byte) (int, error)  { return rw.r.Read(p) }
func (rw clientRW) Write(p []byte) (int, error) { return rw.c.Write(p) }
func (rw clientRW) Close() error                { return rw.c.Close() }

// splice copies bytes in both directions until either side ends.
func splice(a io.ReadWriteCloser, b net.Conn) {
	done := make(chan struct{}, 2)
	cp := func(dst io.Writer, src io.Reader, closeDst func()) {
		if _, err := io.Copy(dst, src); err != nil {
			_ = a.Close()
			_ = b.Close()
		} else {
			closeDst()
		}
		done <- struct{}{}
	}
	go cp(b, a, func() {
		if cw, ok := b.(interface{ CloseWrite() error }); ok {
			_ = cw.CloseWrite()
		} else {
			_ = b.Close()
		}
	})
	go cp(a, b, func() { _ = a.Close() })
	<-done
	<-done
}
