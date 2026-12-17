// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// The rule book: the mainland-China IPv4 CIDR set the split tunnel keeps on
// the phone's own network. It is embedded at build time (internal/chnroute);
// the app can refresh it from APNIC's delegated stats (the same source
// cmd/genchnroute reads) without a new build. A refreshed list is stored in
// the app's files directory and used from then on.

package mobile

import (
	"bufio"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"math/bits"
	"net/http"
	"net/netip"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/AFK-in-RL/yamabiko/internal/chnroute"
)

const (
	apnicStatsURL = "https://ftp.apnic.net/apnic/stats/apnic/delegated-apnic-latest"
	bookFile      = "chnroute.txt"
	// The bare Go client gets 429 from the stats host; a plain UA does not.
	apnicUA = "Yamabiko-Android/1 (chnroute refresh)"
)

var book struct {
	sync.Mutex
	date  string
	cidrs []string
	path  string // refreshed list in the app's files dir ("" = embedded only)
}

func init() {
	book.date, book.cidrs = chnroute.Date(), chnroute.CIDRs()
}

// SetDataDir tells the core where the app's private files are, so a list
// refreshed by UpdateChnroute is reused after a restart.
func SetDataDir(dir string) {
	path := filepath.Join(dir, bookFile)
	book.Lock()
	book.path = path
	book.Unlock()
	if date, cidrs, ok := readBook(path); ok {
		book.Lock()
		book.date, book.cidrs = date, cidrs
		book.Unlock()
		resetChina()
	}
}

// ChnrouteInfo is the rule book's date and size, e.g. "2026-12-17|8796".
func ChnrouteInfo() string {
	book.Lock()
	defer book.Unlock()
	return book.date + "|" + strconv.Itoa(len(book.cidrs))
}

// UpdateChnroute fetches APNIC's delegated stats and replaces the rule book
// with what they list for China. The new list is saved (when SetDataDir was
// called) and takes effect for the next direct dial.
func UpdateChnroute() error {
	cidrs, err := fetchChinaCIDRs(apnicStatsURL)
	if err != nil {
		return err
	}
	date := time.Now().UTC().Format("2006-01-02")
	book.Lock()
	path := book.path
	book.Unlock()
	if path != "" {
		if err := writeBook(path, date, cidrs); err != nil {
			return err
		}
	}
	book.Lock()
	book.date, book.cidrs = date, cidrs
	book.Unlock()
	resetChina()
	return nil
}

func writeBook(path, date string, cidrs []string) error {
	var b strings.Builder
	b.WriteString("# China IPv4 CIDRs, refreshed by the app from APNIC delegated stats.\n")
	b.WriteString("# date: " + date + "\n")
	for _, c := range cidrs {
		b.WriteString(c)
		b.WriteByte('\n')
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, []byte(b.String()), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func readBook(path string) (string, []string, bool) {
	data, err := os.ReadFile(path)
	if err != nil {
		return "", nil, false
	}
	var date string
	var cidrs []string
	for _, l := range strings.Split(string(data), "\n") {
		l = strings.TrimSpace(l)
		if l == "" {
			continue
		}
		if strings.HasPrefix(l, "#") {
			if s, ok := strings.CutPrefix(l, "# date: "); ok {
				date = strings.TrimSpace(s)
			}
			continue
		}
		cidrs = append(cidrs, l)
	}
	if len(cidrs) < 1000 {
		return "", nil, false
	}
	return date, cidrs, true
}

func fetchChinaCIDRs(url string) ([]string, error) {
	client := &http.Client{Timeout: 60 * time.Second}
	req, err := http.NewRequest(http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", apnicUA)
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("APNIC stats: HTTP %s", resp.Status)
	}
	cidrs, err := parseAPNIC(resp.Body)
	if err != nil {
		return nil, err
	}
	if len(cidrs) == 0 {
		return nil, errors.New("APNIC stats listed no China IPv4 ranges")
	}
	return cidrs, nil
}

func parseAPNIC(r io.Reader) ([]string, error) {
	var cidrs []string
	sc := bufio.NewScanner(r)
	sc.Buffer(make([]byte, 1<<20), 1<<20)
	for sc.Scan() {
		f := strings.Split(sc.Text(), "|")
		// apnic|CN|ipv4|1.0.1.0|256|20110414|allocated
		if len(f) < 5 || f[1] != "CN" || f[2] != "ipv4" {
			continue
		}
		start, err := netip.ParseAddr(f[3])
		if err != nil || !start.Is4() {
			continue
		}
		count, err := strconv.ParseUint(f[4], 10, 64)
		if err != nil || count == 0 || count > 0xFFFFFFFF {
			continue
		}
		for _, p := range rangeToCIDRs(start, uint32(count)) {
			cidrs = append(cidrs, p.String())
		}
	}
	if err := sc.Err(); err != nil {
		return nil, err
	}
	sort.Slice(cidrs, func(i, j int) bool {
		return netip.MustParsePrefix(cidrs[i]).Addr().Less(netip.MustParsePrefix(cidrs[j]).Addr())
	})
	return cidrs, nil
}

// rangeToCIDRs splits [start, start+count) into the minimal set of aligned
// CIDRs (same routine as cmd/genchnroute).
func rangeToCIDRs(start netip.Addr, count uint32) []netip.Prefix {
	sb := start.As4()
	s := binary.BigEndian.Uint32(sb[:])
	var out []netip.Prefix
	for count > 0 {
		align := uint32(1) << 31
		if s != 0 {
			align = uint32(1) << bits.TrailingZeros32(s)
		}
		size := uint32(1) << (bits.Len32(count) - 1)
		if align < size {
			size = align
		}
		plen := 32 - bits.TrailingZeros32(size)
		var a [4]byte
		binary.BigEndian.PutUint32(a[:], s)
		out = append(out, netip.PrefixFrom(netip.AddrFrom4(a), plen))
		next := s + size
		count -= size
		if next < s {
			break
		}
		s = next
	}
	return out
}
