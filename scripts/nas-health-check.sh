#!/usr/bin/env bash
# Quick health check for Raspberry Pi 5 Personal NAS (OpenMediaVault + Samba + SATA).
set -euo pipefail

echo "=== Host & Uptime ==="
hostname -I || true
uptime

if command -v vcgencmd >/dev/null 2>&1; then
  echo ""
  echo "=== Raspberry Pi 5 Thermals & Throttling ==="
  vcgencmd measure_temp
  vcgencmd get_throttled
fi

echo ""
echo "=== Core NAS, Container & VPN Services ==="
for svc in openmediavault-engined smbd nmbd smartd docker containerd tailscaled; do
  if systemctl list-unit-files | grep -q "^${svc}.service"; then
    printf "%-28s %s\n" "$svc" "$(systemctl is-active "$svc" || true)"
  fi
done

if command -v tailscale >/dev/null 2>&1; then
  echo ""
  echo "=== Tailscale Status ==="
  tailscale ip -4 || true
  tailscale status || true
fi

if command -v docker >/dev/null 2>&1; then
  echo ""
  echo "=== Running Docker Containers ==="
  sudo docker ps --format "table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}" || true
fi

echo ""
echo "=== Mounted Storage Usage ==="
df -hT -x tmpfs -x devtmpfs

echo ""
echo "=== Block Devices ==="
lsblk -o NAME,SIZE,MODEL,TRAN,FSTYPE,MOUNTPOINT
