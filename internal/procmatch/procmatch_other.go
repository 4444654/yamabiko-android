// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//go:build !windows && !linux

package procmatch

import "net/netip"

// stubMatcher resolves nothing. On platforms without a backend, every Lookup
// misses, so the router falls back
// to its default bucket — i.e. per-app routing is simply inert, never wrong.
type stubMatcher struct{}

// New returns a no-op matcher until this platform's backend is implemented.
func New() Matcher { return stubMatcher{} }

func (stubMatcher) Lookup(netip.Addr, uint16, Proto) (Process, bool) { return Process{}, false }
func (stubMatcher) All() []Flow                                      { return nil }
func (stubMatcher) Refresh() error                                   { return nil }
