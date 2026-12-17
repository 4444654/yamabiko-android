// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// Package chnroute provides the embedded set of China IPv4 CIDRs that yamabiko's
// split tunnel keeps on the direct path (everything else goes through the
// tunnel). The data is baked in at build time from Loyalsoldier/geoip's
// cn.txt (the source the iOS client uses); refresh it with
// `go run ./cmd/genchnroute` and rebuild. Zero external deps.
package chnroute

import (
	"bufio"
	_ "embed"
	"strings"
)

//go:embed chnroute.txt
var raw string

// Date returns the date the embedded list was generated (YYYY-MM-DD, "" if
// the file carries none).
func Date() string {
	for _, l := range strings.SplitN(raw, "\n", 8) {
		if s, ok := strings.CutPrefix(l, "# date: "); ok {
			return strings.TrimSpace(s)
		}
	}
	return ""
}

// CIDRs returns the China IPv4 CIDR strings (comments and blank lines stripped),
// ready to hand to netcfg.SetupSplitRoutes as the direct set.
func CIDRs() []string {
	out := make([]string, 0, 9000)
	sc := bufio.NewScanner(strings.NewReader(raw))
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		out = append(out, line)
	}
	return out
}
