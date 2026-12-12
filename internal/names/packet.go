// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package names

import (
	"encoding/binary"
	"net/netip"
)

// datagram is an IPv4 UDP packet taken apart.
type datagram struct {
	Src, Dst netip.AddrPort
	Payload  []byte // a view into the packet it was read from
}

// parseUDP4 reads an unfragmented IPv4 UDP packet as it comes off the adapter.
func parseUDP4(pkt []byte) (d datagram, ok bool) {
	if len(pkt) < 28 || pkt[0]>>4 != 4 || pkt[9] != 17 {
		return d, false
	}
	ihl := int(pkt[0]&0x0f) * 4
	if ihl < 20 || len(pkt) < ihl+8 || int(binary.BigEndian.Uint16(pkt[2:])) != len(pkt) {
		return d, false
	}
	if binary.BigEndian.Uint16(pkt[6:])&0x3fff != 0 { // a fragment
		return d, false
	}
	udp := pkt[ihl:]
	if int(binary.BigEndian.Uint16(udp[4:])) != len(udp) {
		return d, false
	}
	return datagram{
		Src:     netip.AddrPortFrom(netip.AddrFrom4([4]byte(pkt[12:16])), binary.BigEndian.Uint16(udp)),
		Dst:     netip.AddrPortFrom(netip.AddrFrom4([4]byte(pkt[16:20])), binary.BigEndian.Uint16(udp[2:])),
		Payload: udp[8:],
	}, true
}

func sum16(b []byte, s uint32) uint32 {
	i := 0
	for ; i+1 < len(b); i += 2 {
		s += uint32(b[i])<<8 | uint32(b[i+1])
	}
	if i < len(b) {
		s += uint32(b[i]) << 8
	}
	return s
}

func fold(s uint32) uint16 {
	for s>>16 != 0 {
		s = s&0xffff + s>>16
	}
	return ^uint16(s)
}

// buildUDP4 makes the IPv4 UDP packet that carries payload from src to dst,
// checksums filled in. ok is false when it would not fit in one packet.
func buildUDP4(src, dst netip.AddrPort, payload []byte) (pkt []byte, ok bool) {
	total := 28 + len(payload)
	if total > 65535 || !src.Addr().Is4() || !dst.Addr().Is4() {
		return nil, false
	}
	pkt = make([]byte, total)
	pkt[0] = 0x45
	binary.BigEndian.PutUint16(pkt[2:], uint16(total))
	pkt[8] = 64 // TTL
	pkt[9] = 17 // UDP
	s, d := src.Addr().As4(), dst.Addr().As4()
	copy(pkt[12:], s[:])
	copy(pkt[16:], d[:])
	binary.BigEndian.PutUint16(pkt[10:], fold(sum16(pkt[:20], 0)))
	udp := pkt[20:]
	binary.BigEndian.PutUint16(udp, src.Port())
	binary.BigEndian.PutUint16(udp[2:], dst.Port())
	binary.BigEndian.PutUint16(udp[4:], uint16(len(udp)))
	copy(udp[8:], payload)
	c := fold(sum16(udp, sum16(pkt[12:20], 17+uint32(len(udp)))))
	if c == 0 {
		c = 0xffff // zero would mean "no checksum"
	}
	binary.BigEndian.PutUint16(udp[6:], c)
	return pkt, true
}
