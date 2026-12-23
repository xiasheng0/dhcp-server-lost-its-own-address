#!/usr/bin/env bash
# Read-only checks for a Linux bypass gateway that also serves DHCP.
# Usage: ./check-gateway.sh [interface] [gateway-ip] [main-router-ip]
set -u

IFACE="${1:-enp2s0}"
SELF_IP="${2:-192.168.10.150}"
ROUTER_IP="${3:-192.168.10.1}"

echo "== interface =="
ip -br addr show "$IFACE" || true

echo
echo "== routes =="
ip route || true

echo
echo "== ping main router =="
ping -c 2 -W 2 "$ROUTER_IP" || true

echo
echo "== neighbours =="
ip neigh show dev "$IFACE" || true

echo
echo "== services =="
systemctl is-active dnsmasq systemd-networkd 2>/dev/null || true

echo
echo "== recent DHCP / carrier events =="
journalctl -u systemd-networkd --since "-6 hours" --no-pager 2>/dev/null \
  | grep -E "carrier|DHCP|lease" | tail -30 || true

echo
echo "Check: $IFACE should statically hold $SELF_IP and must not be a DHCP client."
