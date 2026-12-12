// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//go:build !windows && !linux

package netstack

import "net"

// NewBoundDialer falls back to an unbound dialer on platforms without an
// interface-binding implementation yet (the OS default route applies).
func NewBoundDialer(ifaceIndex int, ifaceName string) Dialer {
	_, _ = ifaceIndex, ifaceName
	return &net.Dialer{}
}
