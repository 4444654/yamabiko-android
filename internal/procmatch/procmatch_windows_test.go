// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//go:build windows

package procmatch

import (
	"encoding/binary"
	"net/netip"
	"testing"
)

func TestWindowsMatcherDisambiguatesSamePortByLocalIP(t *testing.T) {
	first := Flow{Proto: TCP, LocalIP: netip.MustParseAddr("192.0.2.10"), LocalPort: 5000, Process: Process{PID: 10}}
	second := Flow{Proto: TCP, LocalIP: netip.MustParseAddr("198.51.100.20"), LocalPort: 5000, Process: Process{PID: 20}}
	m := &winMatcher{
		flows:    []Flow{first, second},
		byKey:    map[uint32][]int{key(TCP, 5000): {0, 1}},
		exeCache: map[uint32]Process{10: first.Process, 20: second.Process},
	}
	got, ok := m.lookupOnce(second.LocalIP, 5000, TCP)
	if !ok || got.PID != 20 {
		t.Fatalf("lookup = %+v, ok=%v; want PID 20", got, ok)
	}
}

func TestWindowsTableParsersBoundClaimedRowsToBuffer(t *testing.T) {
	tcp := make([]byte, 4+24)
	udp := make([]byte, 4+12)
	binary.LittleEndian.PutUint32(tcp, ^uint32(0))
	binary.LittleEndian.PutUint32(udp, ^uint32(0))
	if got := len(parseTCPTable(tcp)); got != 1 {
		t.Fatalf("parseTCPTable returned %d rows, want 1 available row", got)
	}
	if got := len(parseUDPTable(udp)); got != 1 {
		t.Fatalf("parseUDPTable returned %d rows, want 1 available row", got)
	}
}

func TestWindowsMatcherFallsBackToWildcardBinding(t *testing.T) {
	flow := Flow{Proto: UDP, LocalIP: netip.IPv4Unspecified(), LocalPort: 5353, Process: Process{PID: 30}}
	m := &winMatcher{
		flows:    []Flow{flow},
		byKey:    map[uint32][]int{key(UDP, 5353): {0}},
		exeCache: map[uint32]Process{30: flow.Process},
	}
	got, ok := m.lookupOnce(netip.MustParseAddr("10.0.0.4"), 5353, UDP)
	if !ok || got.PID != 30 {
		t.Fatalf("lookup = %+v, ok=%v; want wildcard PID 30", got, ok)
	}
}
