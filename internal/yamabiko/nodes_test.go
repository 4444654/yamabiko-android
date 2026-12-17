// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"bytes"
	"testing"

	"github.com/AFK-in-RL/tsubasa/conf"
	"github.com/AFK-in-RL/tsubasa/crypto"
	"github.com/AFK-in-RL/tsubasa/relay"
	"github.com/AFK-in-RL/yamabiko/internal/approute"
	"github.com/AFK-in-RL/yamabiko/internal/subscribe"
)

func TestNodesFromDocAndPick(t *testing.T) {
	doc, err := conf.Parse([]byte(
		`nodes = ["tsubasa://pw1@a.example:443?transport=tcp&obfs=tls&sni=www.x.com#Tokyo", ` +
			`"tsubasa://pw2@b.example:15300#Osaka"]`))
	if err != nil {
		t.Fatal(err)
	}
	nodes, err := nodesFromDoc(doc)
	if err != nil {
		t.Fatal(err)
	}
	if len(nodes) != 2 || nodes[0].Name != "Tokyo" || nodes[1].Name != "Osaka" {
		t.Fatalf("nodes = %+v", nodes)
	}
	if nodes[0].Transport != "tcp" || nodes[0].SNI != "www.x.com" || !nodes[0].Obfs {
		t.Errorf("Tokyo parsed wrong: %+v", nodes[0])
	}

	if n, ok := pickNode(nodes, "Osaka"); !ok || n.Name != "Osaka" {
		t.Errorf("pick Osaka = %+v ok=%v", n, ok)
	}
	if n, _ := pickNode(nodes, ""); n.Name != "Tokyo" {
		t.Errorf("pick empty should be first (Tokyo), got %s", n.Name)
	}
	if _, ok := pickNode(nodes, "missing"); ok {
		t.Error("pick missing should fail instead of silently selecting the first node")
	}
	if _, ok := pickNode(nil, "x"); ok {
		t.Error("pick from empty should be !ok")
	}
}

func TestNodesFromDocRejectsInvalidURI(t *testing.T) {
	doc, err := conf.Parse([]byte(`nodes = ["other://bad"]`))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := nodesFromDoc(doc); err == nil {
		t.Fatal("expected invalid node URI to error")
	}
}

func TestApplyRulesRejectsMalformedRules(t *testing.T) {
	p := approute.NewPolicy(nil, nil, nil)
	if err := applyRules(p, []string{"cidr,8.8.8.0/24,direct"}); err != nil {
		t.Fatal(err)
	}
	for _, rule := range []string{
		"domain-only",
		"cidr,not-a-cidr,direct",
		"bogus,example.com,direct",
		"cidr,10.0.0.0/8,wat",
	} {
		if err := applyRules(p, []string{rule}); err == nil {
			t.Fatalf("expected error for rule %q", rule)
		}
	}
}

func TestApplyNode(t *testing.T) {
	base := relay.Config{MaxWire: 1452, FEC: relay.FECConfig{Enabled: true}}
	global := crypto.DerivePSK("global password, sufficiently long for test")

	// Node with its own password + TCP + TLS.
	a := applyNode(base, subscribe.Node{
		Name: "A", Server: "a:443", Password: "nodepw", Transport: "tcp",
		Obfs: true, ObfsPrefix: "tls", SNI: "x.com",
	}, global)
	if a.Addr != "a:443" || !a.UseTCP || a.SNI != "x.com" {
		t.Errorf("A build = %+v", a)
	}
	if !a.Cfg.Obfs || a.Cfg.ObfsPrefix != "tls" {
		t.Errorf("A obfs not applied: %+v", a.Cfg)
	}
	if bytes.Equal(a.Cfg.PSK, global) {
		t.Error("A should use its node password, not the global PSK")
	}
	if !bytes.Equal(a.Cfg.PSK, crypto.DerivePSK("nodepw")) {
		t.Error("A PSK should derive from its node password")
	}
	if a.Cfg.MaxWire != 1452 || !a.Cfg.FEC.Enabled {
		t.Error("A should inherit base config (MaxWire/FEC)")
	}

	// Node without a password -> global PSK; UDP; no obfs.
	b := applyNode(base, subscribe.Node{Name: "B", Server: "b:15300", Transport: "udp"}, global)
	if b.UseTCP {
		t.Error("B should be UDP")
	}
	if !bytes.Equal(b.Cfg.PSK, global) {
		t.Error("B (no password) should use the global PSK")
	}
	if b.Cfg.Obfs {
		t.Error("B has no obfs configured")
	}

	// fake-TCP nodes use the datagram client with a fake-TCP relay transport.
	c := applyNode(base, subscribe.Node{Name: "C", Server: "c:15300", Transport: "faketcp-auto"}, global)
	if c.UseTCP {
		t.Error("C should not use the TCP stream client")
	}
	if c.Cfg.Transport != "auto" {
		t.Fatalf("C relay transport = %q, want auto", c.Cfg.Transport)
	}
}

func TestMergeNodeURIs(t *testing.T) {
	got := mergeNodeURIs(
		[]string{"tsubasa://a@h1#A", "tsubasa://b@h2#B", " "},
		[]string{"tsubasa://b@h2#B", "tsubasa://c@h3#C", ""}, // B duplicate, blanks
	)
	want := []string{"tsubasa://a@h1#A", "tsubasa://b@h2#B", "tsubasa://c@h3#C"}
	if len(got) != len(want) {
		t.Fatalf("merged = %v, want %v", got, want)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Errorf("merged[%d] = %q, want %q", i, got[i], want[i])
		}
	}
}
