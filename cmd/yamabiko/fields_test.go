// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package main

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/AFK-in-RL/tsubasa/conf"
)

func TestComposeTOMLPreservesNewTransportFields(t *testing.T) {
	doc := mustDoc(t, `
password = "pw"
exits = ["tokyo=127.0.0.1:15300"]
tun-addr = "10.9.0.2/24"
transport = "tcp"
tcp-sni = "www.example.com"
tcp-insecure = true
socks-listen = "127.0.0.1:1080"
reorder = false
verbose = true

[route]
china-direct = false
direct = ["192.168.0.0/16"]
rules = ["cidr,8.8.8.0/24,direct"]
`)
	out := composeTOML(fieldsFromDoc(doc), doc.Str("password", ""))
	for _, want := range []string{
		`transport = "tcp"`,
		`tcp-sni = "www.example.com"`,
		`tcp-insecure = true`,
		`socks-listen = "127.0.0.1:1080"`,
		`reorder   = false`,
		`verbose  = true`,
		`rules = ["cidr,8.8.8.0/24,direct"]`,
	} {
		if !strings.Contains(out, want) {
			t.Fatalf("composed TOML missing %q:\n%s", want, out)
		}
	}
	if _, err := conf.Parse([]byte(out)); err != nil {
		t.Fatalf("composed TOML should parse: %v\n%s", err, out)
	}
}

func TestComposeTOMLRoundTripsLegacyServer(t *testing.T) {
	t.Setenv("TSUBASA_PASSWORD", "")
	doc := mustDoc(t, `
password = "pw"
server = "127.0.0.1:15300"
active = "127.0.0.1:15300"
tun-addr = "10.9.0.2/24"
`)
	out := composeTOML(fieldsFromDoc(doc), doc.Str("password", ""))
	if !strings.Contains(out, `exits  = ["127.0.0.1:15300=127.0.0.1:15300"]`) {
		t.Fatalf("legacy server was not converted to a named exit:\n%s", out)
	}
	parsed, err := conf.Parse([]byte(out))
	if err != nil {
		t.Fatal(err)
	}
	if err := validateYamabikoDoc(parsed); err != nil {
		t.Fatalf("round-tripped config is invalid: %v\n%s", err, out)
	}
}

// The GUI saves its settings form by posting back what GET /config/fields gave
// it, which the control plane decodes into a fresh cfgFields and composes into
// TOML -- so a key cfgFields does not carry is silently dropped on every save.
func TestFieldsRoundTripFECTarget(t *testing.T) {
	t.Setenv("TSUBASA_PASSWORD", "")
	const base = `
password = "pw"
server = "127.0.0.1:15300"
tun-addr = "10.9.0.2/24"

[fec]
enabled = true
`
	for _, c := range []struct {
		name, extra string
		want        float64 // 0: must stay unset
	}{
		{"set", "target = 0.0005\n", 0.0005},
		{"unset", "", 0},
	} {
		t.Run(c.name, func(t *testing.T) {
			doc := mustDoc(t, base+c.extra)
			b, err := json.Marshal(fieldsFromDoc(doc))
			if err != nil {
				t.Fatal(err)
			}
			var f cfgFields
			if err := decodeJSONStrict(b, &f); err != nil {
				t.Fatal(err)
			}
			out := composeTOML(f, doc.Str("password", ""))
			parsed, err := conf.Parse([]byte(out))
			if err != nil {
				t.Fatalf("composed TOML should parse: %v\n%s", err, out)
			}
			if got := parsed.Has("fec.target"); got != (c.want != 0) {
				t.Fatalf("fec.target present = %v, want %v:\n%s", got, c.want != 0, out)
			}
			if got := parsed.Float("fec.target", 0); got != c.want {
				t.Fatalf("fec.target = %v, want %v", got, c.want)
			}
			if err := validateYamabikoDoc(parsed); err != nil {
				t.Fatalf("round-tripped config is invalid: %v\n%s", err, out)
			}
		})
	}
}

// fec.harq is on unless the file turns it off, so a save through the settings form
// must write an off back as well as an on, and leave a file that never mentioned it on.
func TestFieldsRoundTripFECHARQ(t *testing.T) {
	t.Setenv("TSUBASA_PASSWORD", "")
	for _, c := range []struct {
		name, line string
		want       bool
	}{
		{"on", "harq = true\n", true},
		{"off", "harq = false\n", false},
		{"unset", "", true},
	} {
		t.Run(c.name, func(t *testing.T) {
			doc := mustDoc(t, "password = \"pw\"\nserver = \"127.0.0.1:15300\"\n"+"tun-addr = \"10.9.0.2/24\"\n\n[fec]\nenabled = true\n"+c.line)
			b, err := json.Marshal(fieldsFromDoc(doc))
			if err != nil {
				t.Fatal(err)
			}
			var f cfgFields
			if err := decodeJSONStrict(b, &f); err != nil {
				t.Fatal(err)
			}
			out := composeTOML(f, "pw")
			parsed, err := conf.Parse([]byte(out))
			if err != nil {
				t.Fatalf("composed TOML should parse: %v\n%s", err, out)
			}
			// Read back with the opposite default: the saved file itself must say.
			if got := parsed.Bool("fec.harq", !c.want); got != c.want {
				t.Fatalf("fec.harq = %v after a save through the settings form, want %v:\n%s", got, c.want, out)
			}
			if err := validateYamabikoDoc(parsed); err != nil {
				t.Fatalf("round-tripped config is invalid: %v\n%s", err, out)
			}
		})
	}
}

// `dns` has three states that must survive the settings form apart: absent (the
// default resolvers), a list, and an empty list, which leaves the system's DNS
// alone. `route.ipv6` rides along.
func TestFieldsRoundTripDNSAndRouteIPv6(t *testing.T) {
	t.Setenv("TSUBASA_PASSWORD", "")
	base := "password = pw\nserver = 127.0.0.1:15300\ntun-addr = 10.9.0.2/24\n"
	for _, c := range []struct {
		name, extra string
		wantDNS     []string
		wantBlock   bool
	}{
		{"unset", "", []string{"1.1.1.1", "8.8.8.8"}, true},
		{"a list", "dns = [\"9.9.9.9\"]\n", []string{"9.9.9.9"}, true},
		{"empty", "dns = []\n", nil, true},
		{"ipv6 direct", "dns = []\n[route]\nipv6 = \"direct\"\n", nil, false},
	} {
		t.Run(c.name, func(t *testing.T) {
			doc, err := conf.Parse([]byte(base + c.extra))
			if err != nil {
				t.Fatal(err)
			}
			check := func(stage string, d *conf.Doc) {
				t.Helper()
				if err := validateYamabikoDoc(d); err != nil {
					t.Fatalf("%s: %v", stage, err)
				}
				servers, err := dnsServers(d)
				if err != nil {
					t.Fatalf("%s: %v", stage, err)
				}
				var got []string
				for _, s := range servers {
					got = append(got, s.String())
				}
				if strings.Join(got, ",") != strings.Join(c.wantDNS, ",") || blockIPv6(d) != c.wantBlock {
					t.Fatalf("%s: dns %v block-ipv6 %v, want %v and %v", stage, got, blockIPv6(d), c.wantDNS, c.wantBlock)
				}
			}
			check("as written", doc)
			back, err := conf.Parse([]byte(composeTOML(fieldsFromDoc(doc), "pw")))
			if err != nil {
				t.Fatal(err)
			}
			check("through the form", back)
		})
	}
	// A form that leaves `dns` out altogether must not switch it off.
	var f cfgFields
	if err := decodeJSONStrict([]byte(`{"tun_addr":"10.9.0.2/24","exits":["a=127.0.0.1:1"]}`), &f); err != nil {
		t.Fatal(err)
	}
	d, err := conf.Parse([]byte(composeTOML(f, "pw")))
	if err != nil {
		t.Fatal(err)
	}
	if servers, err := dnsServers(d); err != nil || len(servers) != 2 {
		t.Fatalf("a form without dns gave %v, %v; want the defaults", servers, err)
	}
}

func TestValidateRejectsBadDNSAndRouteIPv6(t *testing.T) {
	t.Setenv("TSUBASA_PASSWORD", "")
	base := "password = pw\nserver = 127.0.0.1:15300\ntun-addr = 10.9.0.2/24\n"
	for name, extra := range map[string]string{
		"an IPv6 resolver":     "dns = [\"2606:4700:4700::1111\"]\n",
		"a hostname":           "dns = [\"dns.google\"]\n",
		"an unknown ipv6 mode": "[route]\nipv6 = \"tunnel\"\n",
	} {
		d, err := conf.Parse([]byte(base + extra))
		if err != nil {
			t.Fatal(err)
		}
		if validateYamabikoDoc(d) == nil {
			t.Errorf("%s was accepted", name)
		}
	}
}

// What a config says of the names desk survives the form, and what it leaves
// unsaid stays unsaid, so the defaults hold.
func TestFieldsRoundTripNames(t *testing.T) {
	full := mustDoc(t, `
password = "pw"
server = "198.51.100.1:443"
tun-addr = "10.9.0.2/24"

[route]
rules = ["suffix,example.com,direct", "cidr,8.8.8.0/24,direct"]

[names]
enabled = false
auto = false
remember = false
domestic = ["223.5.5.5"]
probe = []
subnet = "101.80.0.0/16"
`)
	again := mustDoc(t, composeTOML(fieldsFromDoc(full), "pw"))
	if err := validateYamabikoDoc(again); err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{"names.enabled", "names.auto", "names.remember"} {
		if !again.Has(key) || again.Bool(key, true) {
			t.Errorf("%s lost or changed", key)
		}
	}
	if got := again.Strs("names.domestic"); len(got) != 1 || got[0] != "223.5.5.5" {
		t.Errorf("names.domestic = %v", got)
	}
	if !again.Has("names.probe") || len(again.Strs("names.probe")) != 0 {
		t.Errorf("an empty names.probe must stay written, and empty")
	}
	if again.Str("names.subnet", "") != "101.80.0.0/16" {
		t.Errorf("names.subnet = %q", again.Str("names.subnet", ""))
	}
	if got := again.Strs("route.rules"); len(got) != 2 {
		t.Errorf("route.rules = %v", got)
	}

	// Said nothing of: nothing written, and a client that sends none of the
	// fields does not turn the desk off.
	bare := mustDoc(t, "password = \"pw\"\nserver = \"198.51.100.1:443\"\ntun-addr = \"10.9.0.2/24\"\n")
	out := composeTOML(fieldsFromDoc(bare), "pw")
	if strings.Contains(out, "[names]") {
		t.Errorf("a [names] table appeared from nothing:\n%s", out)
	}
	var f cfgFields
	if err := json.Unmarshal([]byte(`{"tun_addr":"10.9.0.2/24","exits":["a=198.51.100.1:443"]}`), &f); err != nil {
		t.Fatal(err)
	}
	if strings.Contains(composeTOML(f, "pw"), "[names]") {
		t.Error("fields without the names ones wrote a [names] table")
	}
	nc, err := parseNamesConfig(mustDoc(t, composeTOML(f, "pw")))
	if err != nil || !nc.Enabled || !nc.Auto {
		t.Errorf("defaults after a partial form: %+v %v", nc, err)
	}
}
