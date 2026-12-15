# Changelog

Versions follow [semantic versioning](https://semver.org). What yamabiko and
the server it connects to need in common is not a release number but the
tsubasa **wire protocol version** they settle on in the handshake;
`yamabiko -version` prints both.

## 1.0.0-rc.2.1 — 2026-12-15

rc.2 built against tsubasa 1.0.0-rc.2.1, whose streams no longer stand still
on a path losing a fifth of its packets (see tsubasa's changelog): yamabiko
sends uploads through the same code. Nothing else changes; a server of any
release candidate works with it.

## 1.0.0-rc.2 — 2026-12-14

The second release candidate. It needs tsubasa 1.0.0-rc.2 to build; a server
of either release candidate works with it.

### New

- **TCP as streams.** Where the server runs with `-streams`, a TCP
  connection ends in yamabiko and the server opens it again, with one layer
  retransmitting instead of two; see tsubasa's changelog. `streams.tcp =
  false` keeps TCP in packets. UDP stays in packets, where the tunnel's loss
  recovery protects it; `streams.udp = true` sends it as datagrams on the
  stream connection instead, which lost more when measured.
- **Moves without a restart.** With the adapter, moving to another exit or
  node reaches the new one beside the one in use and moves once it answers.
  New connections use the new one; those under way finish where they began.
  Nodes, each with its own password and transport, no longer take a restart.
  `/switch` answers with what moved, and `/status` lists what is finishing.
- **The proxy for the devices at home.** With `socks-listen` on an address
  the local network reaches, the proxy serves the private networks the
  machine is on and nothing else. A device can be given a key (`yamabiko
  -new-key NAME`, or the panel's Devices page, which shows it as a QR code);
  keys are made and revoked while it runs (`/socks/keys`, `/socks/qr`).
  SOCKS5 carries UDP too (UDP ASSOCIATE).
- **The gateway of a home network** (Linux, `gateway.enabled`): devices that
  take the machine as their gateway are carried as its own traffic is, their
  DNS sorted name by name.
- **DNS answers are kept** and given again while they are renewed
  (`names.serve-stale`), so that a name asked often is answered at once.
- **An exit at an IPv6 address.**
- **The panel** speaks English, Chinese and Japanese, has a Devices page,
  shows a move as a change of trains, and is its own title bar. The Windows
  archive carries the panel beside yamabiko.
- **FreeBSD:** the adapter and the proxy, without routing by application,
  the gateway or the panel. README's *Limits* says what was tried there.
- **Packages:** manifests for winget, Chocolatey and Nixpkgs in
  `packaging/`.

### Fixed

- **Windows: direct traffic and new sessions went through the tunnel** on a
  machine where a disconnected adapter still had a default route (Wi-Fi
  switched off beside a cable, for one). The routes that keep direct
  addresses and the servers off the tunnel were made on that adapter and had
  no effect, so addresses meant to go direct went through the tunnel, and a
  reconnect or a move opened its session inside the tunnel. The gateway is
  now chosen among connected adapters, by metrics read rightly, and
  yamabiko's own sockets are bound to the way out besides; a move whose
  socket would still leave by the adapter is refused, in words.

## 1.0.0-rc.1 — 2026-12-12

The first release candidate, and the first under this name in a repository of
its own: until now yamabiko was developed inside tsubasa's.

It is released under the PolyForm Noncommercial License 1.0.0: free to use,
change and pass on for any noncommercial purpose; commercial use needs a
licence from the author (see the README).

### What 1.x promises

- **Config keys** keep their names and meaning. New ones may be added.
- **The control address's endpoints** (`/status`, `/switch`, `/config`,
  `/connections`, `/nodes`, `/subscription`, `/logs`, `/quit`) keep their
  paths and the fields they return. New fields may be added.
- **Not covered:** anything marked experimental below.

### What is in it

- A client for tsubasa tunnels on Windows and Linux: a network adapter that
  carries all traffic, or a local SOCKS5 / HTTP-CONNECT proxy that needs no
  privileges.
- Split routing by destination (domestic addresses direct, the rest
  tunnelled; your own ranges and rules) and by application.
- Several servers, switched without taking the adapter down, and left by
  themselves when the one in use goes silent.
- A subscription: a URL that serves a list of servers, remembered and
  fetched again on request.
- Names sorted at the DNS question: rules by name, suffix, keyword or list
  file, and names no rule names sorted by asking, through the tunnel, what a
  client on a domestic network would be told, a whole site at a time. Real answers only,
  and a route for a single address where its name is to go the other way.
  What the probes found is kept across restarts, encrypted for the user.
- Every transport tsubasa has: UDP, UDP over several paths at once, a TLS
  stream, UDP under a TCP header (Linux).
- A local control address and a desktop panel over it: every server's
  condition, the session's paths, traffic, the log, the settings, and
  starting, stopping and restarting yamabiko.

### Experimental

- **The `direct` group of per-application routing.** See README's limits.
- **`cc.enabled`, congestion control.** tsubasa's; off by default.

### Known limitations

README's *Limits* section is the full list. The one a first user meets: the
tunnel carries IPv4, and IPv6 is refused while it is up so that applications
fall back; on Windows a TCP connection learns of the refusal after about two
seconds and a UDP application is not told at all.
