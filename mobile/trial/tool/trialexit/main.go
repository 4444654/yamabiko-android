// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// Command trialexit is an exit for trying the trial application against: a
// tunnel server that takes streams, with no adapter and no privileges, and a
// page behind it to fetch. CI runs it beside the iOS simulator; it serves as
// well for a first try on a desk, with a phone on the same network.
//
//	trialexit -listen :15300 -password 'only for this test'
//
// It prints the address the page is served at. An exit opens no connection to
// its own loopback, so the page listens on another address of the host.
package main

import (
	"context"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"strings"

	"github.com/AFK-in-RL/tsubasa/crypto"
	"github.com/AFK-in-RL/tsubasa/relay"
	"github.com/AFK-in-RL/tsubasa/sizing"
)

func main() {
	listen := flag.String("listen", "127.0.0.1:15300", "UDP address the exit listens on")
	password := flag.String("password", "", "the tunnel's password (or TSUBASA_PASSWORD)")
	pageSize := flag.Int("page", 256<<10, "bytes of the page served behind the exit")
	flag.Parse()
	if *password == "" {
		*password = os.Getenv("TSUBASA_PASSWORD")
	}
	if *password == "" {
		log.Fatal("trialexit: a password is needed (-password or TSUBASA_PASSWORD)")
	}
	own, err := ownAddress()
	if err != nil {
		log.Fatalf("trialexit: %v", err)
	}
	site, err := net.Listen("tcp", net.JoinHostPort(own, "0"))
	if err != nil {
		log.Fatalf("trialexit: %v", err)
	}
	page := strings.Repeat("the page behind the exit.\n", *pageSize/26+1)[:*pageSize]
	go func() {
		log.Fatal(http.Serve(site, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { _, _ = io.WriteString(w, page) })))
	}()

	addr, err := net.ResolveUDPAddr("udp", *listen)
	if err != nil {
		log.Fatalf("trialexit: %v", err)
	}
	conn, err := net.ListenUDP("udp", addr)
	if err != nil {
		log.Fatalf("trialexit: %v", err)
	}
	// What is not a stream would go to this socket, which reads nothing: the
	// trial application sends streams only.
	sink, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		log.Fatalf("trialexit: %v", err)
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	fmt.Printf("exit %s\npage http://%s/ (%d bytes)\n", conn.LocalAddr(), site.Addr(), len(page))
	srv := relay.NewServer(conn, sink.LocalAddr().(*net.UDPAddr), relay.Config{
		PSK: crypto.DerivePSK(*password), Win: sizing.Window{}, MaxWire: 1452, Policy: sizing.Auto, Streams: true,
	})
	if err := srv.Run(ctx); err != nil && ctx.Err() == nil {
		log.Fatalf("trialexit: %v", err)
	}
}

// ownAddress is an address of this host that is not its loopback.
func ownAddress() (string, error) {
	addrs, err := net.InterfaceAddrs()
	if err != nil {
		return "", err
	}
	for _, a := range addrs {
		if n, ok := a.(*net.IPNet); ok && n.IP.To4() != nil && !n.IP.IsLoopback() && !n.IP.IsLinkLocalUnicast() {
			return n.IP.String(), nil
		}
	}
	return "", fmt.Errorf("this host has no address but its loopback")
}
