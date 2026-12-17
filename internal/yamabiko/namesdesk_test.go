// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"strings"
	"testing"
	"time"
)

// names.serve-stale: an hour unless set; 0 keeps no answers; anything else
// that is not a duration of 0 or more is refused at startup.
func TestNamesServeStaleSetting(t *testing.T) {
	for _, c := range []struct {
		line string
		want time.Duration
		err  bool
	}{
		{"", time.Hour, false},
		{"serve-stale = \"10m\"", 10 * time.Minute, false},
		{"serve-stale = \"0s\"", 0, false},
		{"serve-stale = \"-1m\"", 0, true},
		{"serve-stale = \"soon\"", 0, true},
	} {
		nc, err := parseNamesConfig(mustDoc(t, "password = \"pw\"\n[names]\n"+c.line+"\n"))
		if c.err {
			if err == nil || !strings.Contains(err.Error(), "names.serve-stale") {
				t.Errorf("%q: error %v", c.line, err)
			}
			continue
		}
		if err != nil || nc.ServeStale != c.want {
			t.Errorf("%q: %v, %v; want %v", c.line, nc.ServeStale, err, c.want)
		}
	}
}
