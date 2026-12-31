# Personal Network-Attached Storage (NAS) — Raspberry Pi 5 & OpenMediaVault

A complete build and configuration guide for turning a **Raspberry Pi 5** into a low-power **Personal Network-Attached Storage (NAS)** server using **Raspberry Pi OS Lite (64-bit)** and **OpenMediaVault (OMV)** to manage external SATA drives, static LAN networking, SMART health monitoring, and cross-platform **SMB/CIFS** file shares.

---

## Architecture Overview

```text
┌───────────────────────────┐       USB 3.0 (5 Gbps)       ┌──────────────────────────────┐
│      Raspberry Pi 5       │ ◄──────────────────────────► │  External SATA Drive(s)      │
│  Raspberry Pi OS Lite 64  │                              │  (Powered SATA-to-USB / Bay) │
│  OpenMediaVault + Samba   │                              │  ext4 Filesystem + SMART     │
└─────────────┬─────────────┘                              └──────────────────────────────┘
              │ Gigabit Ethernet (LAN)
              ▼
   ┌─────────────────────┐
   │   Router / Switch   │  (Static IP / DHCP Reservation)
   └──────────┬──────────┘
              │ SMB / CIFS (Port 445)
    ┌─────────┼──────────┐
    ▼         ▼          ▼
 Windows    macOS      Linux
```

---

## Hardware Requirements

- **SBC:** Raspberry Pi 5 (4 GB or 8 GB recommended) + active cooler/case
- **Boot Media:** High-endurance microSD card (32 GB+) or NVMe boot HAT
- **Power Supply:** Official Raspberry Pi 27W USB-C PD Power Supply (essential for stable USB 3.0 power delivery)
- **Storage:** One or more 2.5" / 3.5" SATA HDDs or SSDs
- **Drive Interface:** USB 3.0-to-SATA adapter or externally powered SATA dock/enclosure *(3.5" HDDs require a dedicated 12V external power supply)*
- **Network:** Cat5e/Cat6 Ethernet cable connected directly to your router/switch

---

## Step-by-Step Setup Process

### Step 1: Flash Raspberry Pi OS Lite (64-bit)
1. Open **Raspberry Pi Imager** on your PC.
2. Select **Raspberry Pi 5** as the device and **Raspberry Pi OS Lite (64-bit)** (Debian Bookworm, headless without desktop GUI) as the OS.
3. Click **Edit Settings** before flashing:
   - Set **Hostname** (e.g., `pi-nas.local`).
   - Create a **Username** and strong **Password** (avoid default credentials).
   - Enable **SSH** using password or public-key authentication.
   - Configure locale/timezone.
4. Flash the microSD card, insert it into the Raspberry Pi 5, connect Ethernet and power, and SSH in:
   ```bash
   ssh <username>@pi-nas.local
   ```

---

### Step 2: Update the OS & Prepare Storage Tools
Run a full system upgrade and install basic disk/temperature diagnostics (or use [`scripts/setup-omv-prereqs.sh`](scripts/setup-omv-prereqs.sh)):

```bash
sudo apt update && sudo apt full-upgrade -y
sudo apt install -y curl wget smartmontools hdparm
sudo reboot
```

After reboot, verify that your external SATA drive(s) are detected:
```bash
lsblk -o NAME,SIZE,MODEL,TRAN,FSTYPE,MOUNTPOINT
```
Look for your SATA device (typically `/dev/sda`, `/dev/sdb`, etc.) with `TRAN=usb`.

---

### Step 3: Install OpenMediaVault (OMV)
OpenMediaVault provides a clean web UI for managing storage, filesystems, users, SMART alerts, and SMB shares.

1. **Run the pre-install script and reboot** (this configures persistent Ethernet naming so you don't lose network access during setup):
   ```bash
   wget -O - https://github.com/OpenMediaVault-Plugin-Developers/installScript/raw/master/preinstall | sudo bash
   sudo reboot
   ```

2. **Reconnect via SSH and run the main install script:**
   ```bash
   wget -O - https://github.com/OpenMediaVault-Plugin-Developers/installScript/raw/master/install | sudo bash
   ```

> **Note:** Installation takes several minutes and reconfigures network interfaces cleanly via `netplan`/`systemd-networkd`. Once finished, reboot if not automatically rebooted:
> ```bash
> sudo reboot
> ```

Access the OpenMediaVault Web UI from any browser on your LAN using the Pi's IP address:
- **URL:** `http://<PI_LAN_IP>`
- **Default Web UI Username:** `admin`
- **Default Web UI Password:** `openmediavault` *(change this immediately under **System > General Settings > Web Administrator Password**)*

---

### Step 4: Configure Static Networking
For reliable mapped network drives, assign a permanent LAN IP using **either** approach (DHCP reservation is preferred):
1. **Router DHCP Reservation (Recommended):** Bind the Raspberry Pi 5's `eth0` MAC address to a fixed IP (e.g., `192.168.1.50`) in your router settings.
2. **Static IP inside OMV:**
   - Navigate to **Network > Interfaces** -> select `eth0` -> **Edit**.
   - Change **Method** to **Static**, enter your chosen IPv4 address, netmask (`255.255.255.0`), gateway (router IP), and DNS servers (`1.1.1.1`, `8.8.8.8`).
   - Save and click **Apply**.

---

### Step 5: Wipe, Format & Mount External SATA Drives
> **Warning:** Wiping and creating a filesystem erases all existing data on the target drive. Back up any existing files first.

1. In the OMV Web UI, go to **Storage > Disks** and verify your external SATA drive appears (e.g., `/dev/sda`).
2. *(Optional for new/repurposed drives)* Select the drive and click **Wipe** (`Quick` is usually sufficient).
3. Go to **Storage > File Systems** -> click **+ (Create)** -> **EXT4**.
   - Select your SATA drive (`/dev/sda`) and let OMV format it as `ext4`.
4. Once created, select the filesystem and click **Mount** -> **Save** -> **Apply**.
5. *(Recommended)* Enable **S.M.A.R.T.** health checks:
   - Go to **Storage > S.M.A.R.T. > Settings**, toggle **Enabled**, and enable monitoring on each SATA disk under **Storage > S.M.A.R.T. > Devices**.

---

### Step 6: Create Shared Folders, Users & SMB/CIFS Shares
1. **Create a NAS User:**
   - Go to **Users > Users > Create**, enter a username (e.g., `rishan`) and password, and add the user to the `users` / `sambashare` group.
2. **Create a Shared Folder:**
   - Go to **Storage > Shared Folders > Create**.
   - Name the folder (e.g., `Media`, `Backups`, or `Vault`), choose the mounted `ext4` filesystem, and keep standard permissions (`Administrator: read/write, Users: read/write, Others: read-only`).
   - Click **Privileges** on the shared folder and grant **Read/Write** access to your user.
3. **Enable the SMB/CIFS Service:**
   - Go to **Services > SMB/CIFS > Settings**, toggle **Enabled**, set your Workgroup (default `WORKGROUP`), and save.
4. **Publish the Share:**
   - Go to **Services > SMB/CIFS > Shares > Create**.
   - Select your shared folder, enable **Browseable**, set **Public** to `No` (for private authenticated access), and apply changes.

---

### Step 7: Connect from Client Devices

- **Windows (File Explorer):**
  Open `\\<PI_LAN_IP>\Media` (or map via **This PC > Map network drive**), then sign in with the NAS user created in Step 6.
- **macOS (Finder):**
  Press `Cmd + K` and connect to `smb://<PI_LAN_IP>/Media`.
- **Linux (CLI Mount):**
  ```bash
  sudo mkdir -p /mnt/nas
  sudo mount -t cifs //<PI_LAN_IP>/Media /mnt/nas -o username=<nas_user>,vers=3.0
  ```

---

## Repository Contents

```text
├── README.md                     # Full build, OMV, SATA, networking & SMB guide
├── LICENSE                       # MIT License
├── .gitignore
└── scripts/
    ├── setup-omv-prereqs.sh      # System update, storage tools & disk detection script
    └── nas-health-check.sh       # Pi 5 thermals, OMV/Samba services, mounts & SMART status
```

## Useful Diagnostics

Run the included health-check script on the Raspberry Pi 5 at any time:
```bash
chmod +x scripts/nas-health-check.sh
./scripts/nas-health-check.sh
```

## Troubleshooting Notes

- **USB 3.0 SATA Adapter Quirks:** Some budget USB-to-SATA bridges have buggy UAS (USB Attached SCSI) firmware that causes disconnects under load. Check `dmesg -T | grep -i uas` if drives drop offline; if needed, add a `usb-storage.quirks=<VID>:<PID>:u` entry to `/boot/firmware/cmdline.txt`.
- **Undervoltage / Drive Disconnections:** Never bus-power a 3.5" HDD or multiple 2.5" drives directly from the Pi's USB ports—use an externally powered SATA dock/enclosure and the official 27W Pi 5 PSU.
- **SMB Speed Tuning:** Use wired Gigabit Ethernet (`ethtool eth0` should report `1000Mb/s Full`) rather than Wi-Fi for sustained transfers.
