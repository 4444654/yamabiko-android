// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//go:build linux

package netstack

import (
	"net"
	"syscall"

	"golang.org/x/sys/unix"
)

// NewBoundDialer returns a Dialer that binds every socket to ifaceName via
// SO_BINDTODEVICE, so connections leave through the physical NIC and bypass the
// TUN regardless of the default route. ifaceIndex is unused on Linux. Requires
// CAP_NET_RAW (yamabiko already runs as root for the TUN).
func NewBoundDialer(ifaceIndex int, ifaceName string) Dialer {
	_ = ifaceIndex
	return &net.Dialer{
		Control: func(_, _ string, c syscall.RawConn) error {
			var soErr error
			if err := c.Control(func(fd uintptr) {
				soErr = unix.BindToDevice(int(fd), ifaceName)
			}); err != nil {
				return err
			}
			return soErr
		},
	}
}
