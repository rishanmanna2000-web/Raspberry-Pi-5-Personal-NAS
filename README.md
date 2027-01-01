# Personal Network-Attached Storage (NAS) — Raspberry Pi 5 & OpenMediaVault

A complete build and configuration guide for turning a **Raspberry Pi 5** into a low-power **Personal Network-Attached Storage (NAS)** and self-hosted cloud server using **Raspberry Pi OS Lite (64-bit)**, **OpenMediaVault (OMV)**, **OMV-Extras + Docker Compose**, **Nextcloud**, and **Tailscale**—managing external SATA/SSD drives, static LAN networking, SMART health monitoring, cross-platform **SMB/CIFS** shares, and encrypted remote access.

---

## Architecture Overview

```text
┌───────────────────────────┐       USB 3.0 (5 Gbps)       ┌──────────────────────────────┐
│      Raspberry Pi 5       │ ◄──────────────────────────► │  External SATA / SSD Drives  │
│  Raspberry Pi OS Lite 64  │                              │  • 128 GB SSD (compose,      │
│  OMV + Samba (:445)       │                              │    appdata, Nextcloud data)  │
│  Docker + Nextcloud(:8080)│                              │  • SATA HDDs (ext4 + SMART)  │
│  Tailscale Mesh VPN       │                              └──────────────────────────────┘
└───────┬───────────┬───────┘
        │           │ Encrypted Tailscale Tunnel (Remote Devices)
        │           └───────────────────────────────────────────┐
        │ Gigabit Ethernet (LAN)                                │
        ▼                                                       ▼
┌─────────────────────┐                                 ┌──────────────────────┐
│   Router / Switch   │  (Static IP / DHCP Reservation) │  Remote Clients      │
└──────────┬──────────┘                                 │  (Tailscale Client)  │
           │ SMB (:445) · OMV (:80) · Nextcloud (:8080) └──────────────────────┘
  ┌────────┼──────────┐
  ▼        ▼          ▼
Windows  macOS      Linux / Browser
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

### Step 8: Install OMV-Extras & Docker Compose Plugin
To run containerized apps alongside OMV:

1. **Install OMV-Extras** (unlocks community plugins in OpenMediaVault):
   ```bash
   wget https://github.com/OpenMediaVault-Plugin-Developers/packages/raw/master/install/openmediavault-omvextrasorg_latest_all8.deb
   sudo dpkg -i openmediavault-omvextrasorg_latest_all8.deb
   sudo apt-get update
   ```
2. **Install Docker & OMV Compose Plugin:**
   - In the OMV Web UI, navigate to **System > Plugins**.
   - Search for and install **`openmediavault-compose`** (which installs Docker Engine & Docker Compose alongside the Compose management UI).

---

### Step 9: Configure OMV Compose Shared Folders (128 GB SSD)
1. Under **Storage > Shared Folders**, create two dedicated folders on the **128 GB SSD**:
   - `compose` — stores Docker Compose definitions and stack directories
   - `appdata` — stores persistent container configuration/data
2. Navigate to **Services > Compose > Settings** and link the **`compose`** and **`appdata`** shared folders accordingly, then save and apply.

> **SSH Workspace Note:** Over SSH, local workspace directories `~/log-analyzer` and `~/nextcloud/{app,db,data}` were also created under `/home/rishan/` (`mkdir -p ~/log-analyzer ~/nextcloud/{app,db,data}`). Note that the **live Nextcloud stack** runs directly from OMV's **`compose`** directory on the SSD rather than `~/nextcloud`.

---

### Step 10: Deploy Nextcloud + MariaDB via OMV Compose
1. In the OMV Web UI, go to **Services > Compose > Files > + (Add)** and create a `nextcloud` stack using [`docker/nextcloud/compose.yml`](docker/nextcloud/compose.yml) (and set strong passwords matching [`docker/nextcloud/.env.example`](docker/nextcloud/.env.example)):
   - **`nextcloud-db` (`mariadb:11.8`, internal port `3306`):**
     - Command: `--transaction-isolation=READ-COMMITTED --binlog-format=ROW`
     - Volume: `./db:/var/lib/mysql`
   - **`nextcloud-app` (`nextcloud:apache`, mapped to `8080:80`):**
     - Uses host port `8080` so it does not conflict with OpenMediaVault's Web UI on port `80`
     - Volumes: `./app:/var/www/html` and `./data:/var/www/html/data`
2. Select the `nextcloud` stack and click **Up** to deploy both containers.
3. Verify over SSH that both containers are running:
   ```bash
   sudo docker ps
   ```
   Confirm both `nextcloud-app` and `nextcloud-db` report `Up`.

---

### Step 11: Complete Nextcloud Web Setup
1. Open **`http://<PI_LAN_IP>:8080`** in your browser.
2. Create the Nextcloud **admin** account.
3. Under **Storage & database**, choose **MySQL/MariaDB** and enter the matching container database settings:
   - **Database user:** `nextcloud`
   - **Database password:** *(password configured for `MYSQL_PASSWORD` in the MariaDB container)*
   - **Database name:** `nextcloud`
   - **Database host:** `db`
4. Finish setup to launch your self-hosted Nextcloud dashboard.

---

### Step 12: Set Up Tailscale for Remote Access (Pi & Client)
**Tailscale** creates a WireGuard-based mesh VPN between the Raspberry Pi 5 and your client devices so you can reach OMV, Nextcloud, SMB shares, and SSH securely from outside your home network without opening router ports.

1. **Install & Authenticate Tailscale on the Raspberry Pi 5:**
   ```bash
   curl -fsSL https://tailscale.com/install.sh | sh
   sudo tailscale up
   ```
   Open the login URL printed in the terminal to authorize the Pi in your tailnet, then verify its Tailscale IP:
   ```bash
   tailscale ip -4
   tailscale status
   ```
2. **Install Tailscale on Client Devices:**
   - Install the Tailscale app on your Windows, macOS, Linux, iOS, or Android client and sign in to the **same Tailscale account**.
3. **Access Services Remotely Over Tailscale:**
   - **OMV Web UI:** `http://<PI_TAILSCALE_IP>`
   - **Nextcloud:** `http://<PI_TAILSCALE_IP>:8080` *(if Nextcloud blocks the Tailscale IP or MagicDNS hostname with an untrusted-domain warning, add it to `trusted_domains` in Nextcloud's `config/config.php`)*
   - **SMB Shares:** `\\<PI_TAILSCALE_IP>\<ShareName>` (Windows) or `smb://<PI_TAILSCALE_IP>/<ShareName>` (macOS)
   - **SSH:** `ssh <username>@<PI_TAILSCALE_IP>`

---

## Repository Contents

```text
├── README.md                     # Full build, OMV, SATA, Docker Compose & Nextcloud guide
├── LICENSE                       # MIT License
├── .gitignore
├── docker/
│   └── nextcloud/
│       ├── compose.yml           # Nextcloud (nextcloud:apache) + MariaDB 11.8 stack
│       └── .env.example          # Template environment variables for database passwords
└── scripts/
    ├── setup-omv-prereqs.sh      # System update, storage tools & disk detection script
    └── nas-health-check.sh       # Pi 5 thermals, OMV/Samba/Docker services, mounts & containers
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
