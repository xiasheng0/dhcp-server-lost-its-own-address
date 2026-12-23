# DHCP Server That Lost Its Own Address

A home-network incident report and recovery checklist: a Linux bypass gateway
that also served DHCP for the whole LAN lost its own IP address after a link
flap, taking down DHCP, DNS, and the default gateway for every device.

## Topology

```text
Optical modem
  -> Main router (192.168.10.1, DHCP server disabled)
       -> AP router (bridge/AP mode)
            -> Linux home server / bypass gateway (192.168.10.150)
            -> Workstation (192.168.10.108)
            -> Phones, tablets, and other LAN devices
```

The Linux server ran dnsmasq as the only DHCP server for the LAN and was the
default gateway and DNS server handed out to clients:

```ini
dhcp-range=192.168.10.100,192.168.10.254,255.255.255.0,12h
dhcp-option=3,192.168.10.150
dhcp-option=6,192.168.10.150
```

## Symptoms

- The AP router showed a red status light.
- Phones could join the main router Wi-Fi but had no internet.
- The server and workstation were unreachable over Tailscale.
- From the workstation, the main router answered ping, but the server
  `192.168.10.150` returned `Destination Host Unreachable` with ARP `FAILED`.
- Directly cabling the workstation to the server still could not reach
  `192.168.10.150`.
- The server was powered on and its NIC link light was blinking.

## Root cause

The server itself obtained `192.168.10.150` through DHCP, even though it was
the LAN's only DHCP server and the main router's DHCP server was disabled.

After a carrier/link flap, systemd-networkd logged a lease from an unexpected
DHCP source on a different subnet, then lost that lease:

```text
enp2s0: Lost carrier
enp2s0: DHCP lease lost
enp2s0: Gained carrier
enp2s0: DHCPv4 address 192.168.30.5/24, gateway 192.168.20.2 acquired from 192.168.20.2
...
enp2s0: DHCP lease lost
```

On the server console, the interface was up but had no IPv4 address and no
default route:

```text
enp2s0  UP
tailscale0  UNKNOWN  100.x.x.x/32
```

So the machine was alive; it simply had no LAN identity. Because every client
depended on it for DHCP, DNS, and gateway service, one lost lease became a
whole-home outage.

The source of the unexpected DHCP offer was not identified during the
incident. The AP was a carrier-branded router whose factory management
address collided with the main router's `192.168.10.1`, which remains a
suspect to investigate, not a proven cause.

## Recovery

Temporary recovery on the server console:

```bash
sudo ip addr add 192.168.10.150/24 dev enp2s0
sudo ip route add default via 192.168.10.1 dev enp2s0
ping -c 3 192.168.10.1
```

Permanent fix: give the DHCP server a static address and stop it from acting
as a DHCP client on its LAN interface. With systemd-networkd:

```ini
# /etc/systemd/network/10-enp2s0-static.network
[Match]
Name=enp2s0

[Network]
Address=192.168.10.150/24
Gateway=192.168.10.1
DNS=192.168.10.1
DHCP=no
IPv6AcceptRA=no
```

Then restart systemd-networkd and verify from a second path (console, another
LAN host, or Tailscale) before removing any rollback timer:

```bash
sudo systemctl restart systemd-networkd
ip -br addr show enp2s0
ip route
ping -c 2 192.168.10.1
systemctl is-active dnsmasq
```

Notes:

- Keep the static address inside the DHCP pool only if it is reserved for the
  server's MAC with `dhcp-host`, or exclude it from the pool. Never let the
  pool hand the gateway address to another device.
- Some consumer routers only forward traffic for addresses they believe are
  leased. If a static address is black-holed, test with an in-pool reserved
  address and check the router's client table before assuming the server is
  at fault.
- Prepare a timed rollback before restarting networking remotely, and cancel
  it only after a fresh login succeeds.

## Verification after the fix

- Server `192.168.10.150`, main router `192.168.10.1`, and workstation
  `192.168.10.108` could ping each other.
- dnsmasq issued fresh leases to LAN devices, including the AP.
- The workstation's default route again pointed at `192.168.10.150`.
- Tailscale SSH to both the server and workstation recovered.
- Proxy and DNS services on the server were active again.

## Lessons

1. A DHCP server must not depend on DHCP for its own LAN address.
2. A red AP light can be a downstream symptom; test each segment with ping
   and ARP before rebooting hardware.
3. `Destination Host Unreachable` plus ARP `FAILED` means the address is
   absent, not merely that a service is down.
4. Link lights prove power and carrier, not IP configuration.
5. Keep one out-of-band path: a second host on the LAN, a phone hotspot for
   the workstation, or physical console access.
6. Audit the LAN for rogue DHCP servers, especially carrier routers in AP
   mode whose factory defaults collide with the main router.

## Files

- `examples/10-enp2s0-static.network` — systemd-networkd static config.
- `examples/lan-dhcp.conf` — dnsmasq LAN DHCP example with gateway/DNS
  pointing at the server.
- `scripts/check-gateway.sh` — read-only checks for address, route, ARP,
  dnsmasq, and recent networkd DHCP events.

## License

MIT. See `LICENSE`.
