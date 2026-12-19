// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// Package subscribe handles tsubasa node share-links and subscriptions — the
// dominant way people distribute and import proxy nodes. A node is encoded as a
// tsubasa:// URI; a subscription is a (usually base64-wrapped) list of them,
// fetched from a URL. The client imports a subscription into its exit list.
//
//	tsubasa://PASSWORD@host:port?obfs=tls&transport=tcp&sni=www.example.com#Tokyo
package subscribe

import (
	"context"
	"encoding/base64"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
)

const (
	maxSubscriptionBody  = 4 << 20
	maxSubscriptionNodes = 4096
)

// Node is one importable tsubasa exit.
type Node struct {
	Name       string `json:"name"`
	Server     string `json:"server"` // host:port
	Password   string `json:"password"`
	Transport  string `json:"transport"`   // "udp" (default), "tcp", "faketcp", or "faketcp-auto"
	Obfs       bool   `json:"obfs"`        // outer obfuscation on
	ObfsPrefix string `json:"obfs_prefix"` // "tls" / "none"
	SNI        string `json:"sni"`         // TLS server name (tcp transport)
}

// ParseURI parses one tsubasa:// share-link.
func ParseURI(s string) (Node, error) {
	u, err := url.Parse(strings.TrimSpace(s))
	if err != nil {
		return Node{}, err
	}
	if u.Scheme != "tsubasa" {
		return Node{}, fmt.Errorf("subscribe: not a tsubasa:// URI (%q)", u.Scheme)
	}
	if u.Host == "" {
		return Node{}, fmt.Errorf("subscribe: missing host in %q", s)
	}
	host, port, err := net.SplitHostPort(u.Host)
	if err != nil || host == "" {
		return Node{}, fmt.Errorf("subscribe: server must be host:port in %q", s)
	}
	pn, err := strconv.Atoi(port)
	if err != nil || pn <= 0 || pn > 0xFFFF {
		return Node{}, fmt.Errorf("subscribe: bad port %q in %q", port, s)
	}
	q := u.Query()
	n := Node{
		Name:       u.Fragment,
		Server:     u.Host,
		Transport:  strings.ToLower(q.Get("transport")),
		ObfsPrefix: strings.ToLower(q.Get("obfs")),
		SNI:        q.Get("sni"),
	}
	if u.User != nil {
		n.Password = u.User.Username()
		if suffix, ok := u.User.Password(); ok {
			n.Password += ":" + suffix
		}
	}
	if n.Transport == "" {
		n.Transport = "udp"
	}
	switch n.Transport {
	case "udp", "tcp", "faketcp", "faketcp-auto":
	default:
		return Node{}, fmt.Errorf("subscribe: bad transport %q", n.Transport)
	}
	// "quic" is the client's name for obfuscation whose prefix is a random
	// piece of a QUIC-looking first datagram (the config's prefix none): the
	// link carries it as obfs=quic so that "on, prefix none" has a spelling.
	switch n.ObfsPrefix {
	case "", "none":
		n.Obfs = false
	case "tls":
		n.Obfs = true
	case "quic":
		n.Obfs = true
		n.ObfsPrefix = "none"
	default:
		return Node{}, fmt.Errorf("subscribe: bad obfs %q", n.ObfsPrefix)
	}
	if n.Name == "" {
		n.Name = u.Host // include the port so unnamed nodes on one host stay distinct
	}
	return n, nil
}

// URI renders the node as a tsubasa:// share-link (inverse of ParseURI).
func (n Node) URI() string {
	u := url.URL{Scheme: "tsubasa", Host: n.Server, Fragment: n.Name}
	if n.Password != "" {
		u.User = url.User(n.Password)
	}
	q := url.Values{}
	if n.Transport != "" && n.Transport != "udp" {
		q.Set("transport", n.Transport)
	}
	if n.Obfs {
		p := n.ObfsPrefix
		switch p {
		case "":
			p = "tls"
		case "none":
			p = "quic" // ParseURI reads quic as obfuscation with the prefix none
		}
		q.Set("obfs", p)
	}
	if n.SNI != "" {
		q.Set("sni", n.SNI)
	}
	u.RawQuery = q.Encode()
	return u.String()
}

// ParseSubscription parses a subscription body: optionally base64-wrapped,
// newline-separated tsubasa:// URIs. Non-tsubasa and blank lines are skipped.
func ParseSubscription(body []byte) ([]Node, error) {
	text := strings.TrimSpace(string(body))
	if decoded, ok := tryBase64(text); ok {
		text = decoded
	}
	var nodes []Node
	for _, line := range strings.FieldsFunc(text, func(r rune) bool { return r == '\n' || r == '\r' }) {
		line = strings.TrimSpace(line)
		if !strings.HasPrefix(line, "tsubasa://") {
			continue
		}
		n, err := ParseURI(line)
		if err != nil {
			return nil, err
		}
		nodes = append(nodes, n)
		if len(nodes) > maxSubscriptionNodes {
			return nil, fmt.Errorf("subscribe: node count exceeds %d", maxSubscriptionNodes)
		}
	}
	if len(nodes) == 0 {
		return nil, fmt.Errorf("subscribe: no tsubasa:// nodes found")
	}
	return nodes, nil
}

// Fetch downloads a subscription URL and parses it.
func Fetch(ctx context.Context, subURL string) ([]Node, error) {
	ctx, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, subURL, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "yamabiko")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("subscribe: HTTP %d", resp.StatusCode)
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxSubscriptionBody+1))
	if err != nil {
		return nil, err
	}
	if len(body) > maxSubscriptionBody {
		return nil, fmt.Errorf("subscribe: body exceeds %d bytes", maxSubscriptionBody)
	}
	return ParseSubscription(body)
}

// tryBase64 attempts to decode text as base64 (any common variant). It only
// reports success if the decoded bytes actually look like a node list, so a
// plaintext subscription is left untouched.
func tryBase64(text string) (string, bool) {
	compact := strings.Join(strings.Fields(text), "") // base64 may be wrapped
	for _, enc := range []*base64.Encoding{
		base64.StdEncoding, base64.RawStdEncoding,
		base64.URLEncoding, base64.RawURLEncoding,
	} {
		if dec, err := enc.DecodeString(compact); err == nil && strings.Contains(string(dec), "tsubasa://") {
			return string(dec), true
		}
	}
	return "", false
}
