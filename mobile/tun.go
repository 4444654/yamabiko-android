// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// The Android VPN data plane. VpnService raises a TUN interface that carries
// all of the phone's traffic; StartTun reads those IP packets, a gVisor
// netstack terminates the TCP connections and UDP flows in them, and every
// flow is dialled through the core's local SOCKS5 proxy (socks-listen), which
// carries it down the tsubasa tunnel. The application's own traffic (the
// core's tunnel sockets) is kept out of the VPN by the service
// (addDisallowedApplication), so the loop closes here and not on the phone.

package mobile

import (
	"context"
	"errors"
	"fmt"
	"net"
	"os"
	"sync"
	"syscall"
	"time"

	"github.com/AFK-in-RL/yamabiko/internal/netstack"
)

var tunState struct {
	sync.Mutex
	cancel  context.CancelFunc
	done    chan struct{}
	lastErr string
}

// StartTun runs the VPN data plane over a TUN file descriptor (the one
// VpnService.Builder.establish returned) and returns when StopTun is called or
// the descriptor closes. mtu is the TUN's MTU; socksAddr is the local SOCKS5
// proxy the core listens on (socks-listen). rule selects the split: China
// destinations direct, everything else through the proxy (false tunnels
// everything). One TUN runs at a time.
func StartTun(fd int, socksAddr string, mtu int, rule bool) error {
	tunState.Lock()
	if tunState.cancel != nil {
		tunState.Unlock()
		return errors.New("a TUN is running already: stop it first")
	}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	tunState.cancel, tunState.done, tunState.lastErr = cancel, done, ""
	tunState.Unlock()

	err := runTun(ctx, fd, socksAddr, mtu, rule)

	tunState.Lock()
	if tunState.done == done {
		tunState.cancel = nil
		if err != nil {
			tunState.lastErr = err.Error()
		}
	}
	tunState.Unlock()
	close(done)
	return err
}

// StopTun ends the TUN started by StartTun and returns when it has ended. It
// does nothing when no TUN is running.
func StopTun() {
	tunState.Lock()
	cancel, done := tunState.cancel, tunState.done
	tunState.Unlock()
	if cancel == nil {
		return
	}
	cancel()
	<-done
}

// TunLastError says why the TUN last ended by itself, or nothing.
func TunLastError() string {
	tunState.Lock()
	defer tunState.Unlock()
	return tunState.lastErr
}

func runTun(ctx context.Context, fd int, socksAddr string, mtu int, rule bool) error {
	if mtu <= 0 || mtu > 65535 {
		return fmt.Errorf("tun: bad mtu %d", mtu)
	}
	// A non-blocking descriptor lets os.NewFile poll it, so the read below
	// honours a deadline and a cancelled context is seen within a second.
	_ = syscall.SetNonblock(fd, true)
	f := os.NewFile(uintptr(fd), "tun")
	if f == nil {
		return errors.New("tun: bad file descriptor")
	}

	socks := socks5Dialer{addr: socksAddr}
	var dialer netstack.Dialer = socks
	if rule {
		dialer = &splitDialer{socks: socks, china: chinaIPs()}
	}
	eng, err := netstack.New(uint32(mtu), dialer, func(pkt []byte) error {
		_, werr := f.Write(pkt)
		return werr
	})
	if err != nil {
		return err
	}
	defer eng.Close()
	go eng.Run(ctx)

	buf := make([]byte, 65535)
	deadlineOK := true
	for {
		if deadlineOK {
			if derr := f.SetReadDeadline(time.Now().Add(500 * time.Millisecond)); derr != nil {
				deadlineOK = false
			}
		}
		n, rerr := f.Read(buf)
		if n > 0 {
			eng.Inject(buf[:n])
		}
		if rerr != nil {
			if ne, ok := rerr.(net.Error); ok && ne.Timeout() {
				if ctx.Err() != nil {
					return nil
				}
				continue
			}
			if ctx.Err() != nil {
				return nil
			}
			if errors.Is(rerr, os.ErrClosed) {
				return nil
			}
			return rerr
		}
		if ctx.Err() != nil {
			return nil
		}
	}
}
