// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//go:build windows

package netstack

import (
	"encoding/binary"
	"net"
	"syscall"

	"golang.org/x/sys/windows"
)

// Winsock option numbers (ws2ipdef.h). x/sys/windows doesn't export these.
const (
	ipUnicastIf   = 31 // IP_UNICAST_IF   (IPPROTO_IP)
	ipv6UnicastIf = 31 // IPV6_UNICAST_IF (IPPROTO_IPV6)
)

// NewBoundDialer returns a Dialer that pins every socket to the interface with
// index ifaceIndex via IP_UNICAST_IF, so connections leave through the physical
// NIC and bypass the TUN regardless of the default route. ifaceName is unused
// on Windows. This is how the "direct" bucket reaches the internet without the
// blocked raw-socket path.
func NewBoundDialer(ifaceIndex int, ifaceName string) Dialer {
	_ = ifaceName
	return &net.Dialer{
		Control: func(_, _ string, c syscall.RawConn) error {
			var soErr error
			if err := c.Control(func(fd uintptr) {
				h := windows.Handle(fd)
				// IPv4 IP_UNICAST_IF takes the index in NETWORK byte order;
				// encode it as such and reinterpret as the host int we pass in.
				var be [4]byte
				binary.BigEndian.PutUint32(be[:], uint32(ifaceIndex))
				soErr = windows.SetsockoptInt(h, windows.IPPROTO_IP, ipUnicastIf,
					int(binary.LittleEndian.Uint32(be[:])))
				if soErr == nil {
					// IPv6 IPV6_UNICAST_IF takes the index in HOST byte order.
					_ = windows.SetsockoptInt(h, windows.IPPROTO_IPV6, ipv6UnicastIf, ifaceIndex)
				}
			}); err != nil {
				return err
			}
			return soErr
		},
	}
}
