#!/usr/bin/env bash
# Prepare Raspberry Pi OS Lite (64-bit) before installing OpenMediaVault.
set -euo pipefail

echo "=== Updating package lists and upgrading system ==="
sudo apt-get update
sudo apt-get full-upgrade -y

echo "=== Installing storage & diagnostic utilities ==="
sudo apt-get install -y curl wget smartmontools hdparm ethtool

echo "=== Detected block devices ==="
lsblk -o NAME,SIZE,TYPE,TRAN,FSTYPE,MOUNTPOINT

echo ""
echo "Prerequisites complete. Next, run the OMV pre-install script and reboot:"
echo "  wget -O - https://github.com/OpenMediaVault-Plugin-Developers/installScript/raw/master/preinstall | sudo bash"
echo "  sudo reboot"
echo "Then reconnect via SSH and run the main OMV install script:"
echo "  wget -O - https://github.com/OpenMediaVault-Plugin-Developers/installScript/raw/master/install | sudo bash"
