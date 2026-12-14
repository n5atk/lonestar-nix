# LoneStar *Nix: Build Guide

**Kit version 1.6.8** <!-- ver -->

This guide goes with `lonestar-nix-kit-1.6.8.zip`. <!-- ver -->

LoneStar *Nix is a Linux Mint Cinnamon remaster. It's a normal daily-driver desktop with a full ham radio and emergency-comms station built in. Radio programs never run in the background. You open **LoneStar Shack** when you want to operate, and closing it shuts every radio program down.

This kit turns the official Mint ISO into a LoneStar ISO using **Cubic** (Custom Ubuntu ISO Creator) and one setup script.

> **Not affiliated with Linux Mint.** LoneStar *Nix is an independent, unofficial project. It is built from Linux Mint, but the author is not affiliated with, employed by, or endorsed by Linux Mint or its team. "Linux Mint" and the Mint logo are trademarks of their owners. Do not ask Mint for support with LoneStar *Nix; problems with this kit or ISO are the LoneStar author's to fix.

---

## 1. What's in the build

| Area | Included |
|---|---|
| **Daily driver** | Mint Cinnamon base (Firefox, Thunderbird, LibreOffice, Timeshift) + VLC, KeePassXC, GIMP, GParted, Remmina, btop, fastfetch |
| **Digital modes** | fldigi, flrig, flmsg (ICS forms), flamp, flwrap, **WSJT-X**, **JS8Call**, Hamlib (rigctld), TQSL |
| **Logging** | **QLog** (main logbook: CAT via Hamlib, auto-logs WSJT-X/JS8Call, LoTW/eQSL/Club Log/QRZ upload), CQRLOG, KLog, Xlog, TLF (contests) |
| **Propagation** | **VOACAP** (voacapl engine + pythonprop GUI) for point-to-point predictions, **Band Conditions** tool (solar flux, A/K index, band-by-band day/night, cached for offline), Gpredict for satellites |
| **Winlink / packet** | **Pat** Winlink client, **Direwolf** soundcard TNC, **QtSoundModem** (UZ7HO-style sound modem for FM 1200 / HF 300 baud packet), **QtTermTCP** packet terminal, **AX.25** tools + apps, LinPac, Xastir, YAAC |
| **HF modems** | **ARDOP** (ardopcf, open source, for HF Winlink with Pat), **Mercury** (Rhizomatica HERMES, open source, built from source), **VARA HF** and **VARA FM** via Wine (installer helper; VARA itself is not bundled, see §10) |
| **Winlink clients** | **Pat** (native Linux) and **Winlink Express** via Wine (one-click installer, shares VARA's Wine setup, see §10) |
| **Wine** | Wine from Ubuntu + winetricks, with **Wine Mono** and **Wine Gecko** matched to that Wine version and preinstalled system-wide (no download prompts) |
| **SDR** | GQRX, SDR++ (nightly), CubicSDR, rtl-sdr, SoapySDR, multimon-ng, Gpredict, **CHIRP** |
| **Grid-down** | Kiwix (offline Wikipedia/medical), QMapShack + offline maps, **Garmin GPS map downloader** (Texas/USA, copies to the unit), gpsd, FoxtrotGPS, printable e-comm reference |
| **Desktop** | **Conky** panel: Daily Driver / Radio Mode indicator, Zulu + local clocks, callsign/grid, live band conditions, CPU/load/temp, RAM, swap, disk, battery, network speed/IP, top processes |
| **LoneStar tools** | LoneStar Shack, Station Setup wizard, Grid Square tool, Offline Pack downloader, VARA installer, E-Comm Quick Reference |
| **Branding** | Mint wallpapers, logos, welcome screen, login background, boot splash and installer slideshow images replaced with LoneStar art |

---

## 2. What you need

- **A Linux Mint or Ubuntu computer to build on** (Cubic runs on Ubuntu-based systems), with **~30 GB free disk** and internet.
- **The Linux Mint Cinnamon ISO** from linuxmint.com. The current release is **Mint 22.3 "Zena"** (Ubuntu 24.04 base, supported to 2029). **Mint 27 "Adrien"** (Ubuntu 26.04 base) is due around Christmas 2026. The kit works on both, because it looks up the Ubuntu base at build time.
- About **1–2 hours** for the first build. Mercury compiling and the package downloads take most of it.

---

## 3. Install Cubic

```bash
sudo apt-add-repository universe
sudo apt-add-repository ppa:cubic-wizard/release
sudo apt update
sudo apt install --no-install-recommends cubic
```

---

## 4. Build the ISO

### 4.1 Start a project
1. Make an empty folder, e.g. `~/lonestar-build`, and unzip this kit somewhere handy (e.g. `~/lonestar-nix`).
2. Open **Cubic**, select `~/lonestar-build` as the project directory, and click **Next**.
3. **Original ISO:** pick the Mint Cinnamon ISO.
4. **Custom ISO fields:**
   - Version: `1.6.8` (match `DISTRO_VERSION` in `lonestar.conf`; the build prints it when it starts) <!-- ver -->
   - Filename: `lonestar-nix-1.6.8-amd64.iso` (some Cubic versions ignore this; step 4.4 fixes it) <!-- ver -->
   - Volume ID: `LoneStar Nix 1.6.8` (no `*`, because volume IDs only allow plain characters) <!-- ver -->
   - Release: `LoneStar *Nix`
   - Disk name: `LoneStar *Nix 1.6.8 "Lone Star"` (the installer copies this name into apt as a `cdrom:` source; LoneStar switches that entry off automatically on the installed system) <!-- ver -->
5. Click **Next**. Cubic unpacks the ISO and opens a **root terminal inside the new system** (the chroot).

### 4.2 Copy the kit in and run it
1. In Cubic's terminal: `cd /root`
2. Click Cubic's **copy (📋) button** at the top of the terminal, or drag the `lonestar-nix` **folder** onto the terminal window, and choose **Copy**. It lands in `/root/lonestar-nix`.
3. Optional: edit what gets installed:
   ```bash
   nano /root/lonestar-nix/lonestar.conf
   ```
4. Run it:
   ```bash
   cd /root/lonestar-nix
   bash lonestar-setup.sh
   ```
5. At the end, a **build report** lists anything that was skipped, such as a package that isn't in this Ubuntu base or a GitHub download that failed. The full logs are in `/var/log/lonestar-build/`. You can re-run the whole script, or just one module:
   ```bash
   bash lonestar-setup.sh 30-winlink-packet
   ```
6. When you're happy, delete the kit so it doesn't ship in the ISO: `rm -rf /root/lonestar-nix`
7. **On the host** (a normal terminal, not Cubic's), while Cubic still shows its terminal page, run this from the kit folder with your Cubic project folder:
   ```bash
   bash lonestar-cubic-boot.sh ~/lonestar-build
   ```
   Mint writes `username=mint hostname=mint` on every live boot line, and the boot line overrides everything inside the system. This script changes those lines to **lonestar@lonestar** and renames the boot menu entries to **LoneStar *Nix 1.6.1**. It should finish with *"Live boot lines: N of N use lonestar@lonestar"*. Safe to run again; Mint's originals are kept in `lonestar-boot-backup/` in the project folder. If it says *Permission denied*, run it with `sudo`.

### 4.3 Finish in Cubic
1. Click **Next**. Cubic analyses the packages.
2. **Package Manifest page:** leave the defaults. The "Typical" column removes the live installer from the installed system. Just make sure no radio or Wine packages (e.g. `wine32:i386`) are ticked for removal.
3. **Options → Kernel:** pick the kernel the build report names (*"Live kernel: …"*). The build keeps Mint's original kernel for the live USB, because a kernel pulled in by updates can leave the ISO unbootable (*"you need to load the kernel first"*). Installed systems still get kernel updates afterwards. Cubic copies that kernel's boot files (initrd) into the ISO. The setup script rebuilt them as its last branding step, so the live session logs in as **lonestar@lonestar** with the LoneStar boot splash.
4. **Options → Boot:** nothing to do. The lines should already show `username=lonestar hostname=lonestar` and *"Start LoneStar *Nix 1.6.1"* (from step 4.2.7). If they still say mint, run `lonestar-cubic-boot.sh` again and reopen the tab.
5. **Options → Compression:** `zstd` (fast) or `xz` (smallest).
6. Click **Generate**. The ISO is saved in your **project folder** (e.g. `~/lonestar-build/`). Its name may still be Mint's with a date added, and your Cubic version may not write a checksum. Both are fixed in the next step.

### 4.4 Name the ISO and make checksums
Back on your **host** (a normal terminal, not Cubic), from the kit folder:
```bash
bash ~/lonestar-nix/lonestar-finish-iso.sh ~/lonestar-build
```
It finds the newest ISO in the project folder, renames it `lonestar-nix-<version>-amd64.iso`, and writes `.sha256` and `.md5` files next to it. Keep the rest of the project folder (`custom-root` and so on): Cubic can reopen it later to make changes without starting over.

---

## 5. Test it before you trust it

Boot the ISO in a VM (GNOME Boxes, VirtualBox or virt-manager, 4 GB RAM, 40 GB disk), then install it.

- [ ] Live desktop icon reads **Install LoneStar \*Nix** with the LoneStar logo
- [ ] Boot splash shows the LoneStar logo, not Mint
- [ ] Login screen and desktop show LoneStar wallpaper; menu button shows the LoneStar logo
- [ ] Mint Welcome screen does **not** appear; **Station Setup** appears at first login on the installed system; the live session shows the shorter live-USB prompt instead
- [ ] Menu → **Radio & E-Comm** lists all the ham programs; other menus don't
- [ ] Conky panel shows UTC, callsign, grid, `Shack OFF`
- [ ] **LoneStar Shack** → pick FT8 → WSJT-X opens → close the Shack window → WSJT-X and jt9 are gone (`pgrep -a jt9` prints nothing)
- [ ] `lonestar-grid 30.2672 -97.7431` prints `EM10dg`
- [ ] `mercury -h`, `pat version`, `direwolf -h`, `js8call --version`, `chirp --help` all run
- [ ] On real hardware: plug in a radio cable → `/dev/ttyUSB0` appears and stays (brltty/ModemManager not grabbing it)

---

## 6. Live USB, installing, and a persistent go-kit stick

The finished ISO is a **live ISO with a built-in installer**, just like stock Mint.

### 6.1 Run it live
Write the ISO to a USB stick (8 GB or larger) with balenaEtcher, Mint's **USB Image Writer**, or Ventoy (see 6.3), then boot from it.
- You get the full LoneStar desktop: Shack, every radio app, Conky, maps, and the reference sheet. Nothing touches the computer's hard drive.
- On first login, a small **"You're running LoneStar from USB"** prompt offers Station Setup for the session. Choose *Set up station*, *Not now*, or *Don't ask again*.
- The live USB logs straight in as **lonestar@lonestar**, with no password, like stock Mint. The account you create in the installer is your own, with your own password.
- Radio USB-serial cables (CAT, TNC, Digirig) work right away. A live-only udev rule opens `ttyUSB*`/`ttyACM*` to the live user, so there's no group change or log-out. Installed systems don't get this rule; there, Station Setup adds you to `dialout` instead.
- On a **plain** stick, everything you change (callsign, VARA, downloaded maps) is lost at shutdown. Use 6.3 if you want it kept.

### 6.2 Install to the hard drive
**Updates:** the installed system is a normal Mint daily driver. Update Manager keeps getting Linux Mint and Ubuntu updates (security, kernel, Firefox, etc.), and the QLog PPA updates QLog. The installer adds the install USB to the package sources as `cdrom:[LoneStar *Nix…]`. LoneStar switches that entry off automatically at boot, so updates never ask for the USB. Pat, SDR++ and Mercury came from outside apt: rebuild the ISO, or re-run their module, to refresh them.

Double-click **Install LoneStar \*Nix** on the live desktop. (The kit renames Mint's installer launcher and gives it the LoneStar icon.) It's Mint's normal installer: language, keyboard, multimedia codecs, partitioning (side-by-side with Windows, erase disk, LVM/encryption), user account. It copies the LoneStar system exactly as it runs live. After the reboot and first login, **Station Setup** runs automatically.

**Install from a directly written stick, not Ventoy.** Ventoy is fine for running live (6.1, 6.3), but when you install from it, the installer can try to put the boot loader on the Ventoy stick's own small EFI partition. It then stops near the end with *"grub-probe: error: cannot find a GRUB drive for /dev/sdX2"* (shown in `/var/log/syslog`). Write the ISO to a spare stick with **USB Image Writer** or balenaEtcher for installing. If an install already stopped there, see "Installer crashes near the end" in section 13.

**Dual boot with Linux Mint (or Windows).**
1. Boot the LoneStar USB in **UEFI** mode, the same way the installed system boots.
2. Make free space *before* starting the installer. Open **GParted** on the live desktop, shrink the existing Mint (or Windows) partition, leave at least 60 GB unallocated, and click Apply. Shrinking inside the installer is the slowest, riskiest step, and a failure there looks like a crash partway through.
3. In the installer choose **Something else**:
   - Select the free space → **+** → ext4, mount point `/`.
   - Leave the existing **EFI System Partition** as it is: type *EFI*, **not** formatted. Both systems share it.
   - Don't touch the Mint partitions, and don't share Mint's `/home`. Settings from two systems in one home folder get mixed up.
   - Set *Device for boot loader installation* to the hard drive itself (`/dev/nvme0n1` or `/dev/sda`), not a partition and not the USB.
4. After reboot, the LoneStar boot menu lists **LoneStar \*Nix**, **Linux Mint** and Windows, waiting 10 seconds. Whichever system updates its boot loader last owns the menu, and both list each other. If Mint's menu ever stops showing LoneStar, run `sudo update-grub` in Mint.

Tip: on the installer's partitioning screen, choose **Encrypt** for a laptop that leaves the house. A go-kit can be lost or stolen.

### 6.3 Persistent go-kit USB (Ventoy)
**Quick way (1.6.8):** `sudo bash lonestar-make-stick.sh --iso lonestar-nix-1.6.8-amd64.iso` does steps 1-4 below for you (use `--dry-run` first to see it). On a stick that already has Ventoy it only swaps the ISO and keeps `persistence.dat`. The manual steps follow. <!-- ver -->

A persistent stick keeps your callsign, rig settings, VARA install, logbook and offline maps between boots. It's a complete station you can plug into any PC.

1. **Get Ventoy** from ventoy.net (Linux .tar.gz), extract it, and install it to the stick. **This erases the stick.**
   ```bash
   sudo ./Ventoy2Disk.sh -i /dev/sdX        # sdX = your USB stick (check with lsblk!)
   ```
2. **Copy the ISO** to the big Ventoy partition. Give it a simple filename with no spaces, e.g. `lonestar-nix-1.0-amd64.iso`.
3. **Create the persistence file** (size in MB; 16 GB leaves room for VARA, logs and a Texas map; make it bigger if you want Wikipedia):
   ```bash
   sudo ./CreatePersistentImg.sh -s 16384 -l casper-rw
   ```
   That makes `persistence.dat`. Copy it to the root of the Ventoy partition. The label **must** be `casper-rw` for Mint 22.x. (Mint 27's new live system may want a different label; check Ventoy's persistence page when you build on 27.)
4. **Tell Ventoy to use it:** create a folder `ventoy` on the stick and save this as `ventoy/ventoy.json`:
   ```json
   {
     "persistence": [
       { "image": "/lonestar-nix-1.0-amd64.iso", "backend": "/persistence.dat" }
     ]
   }
   ```
   The filenames must match exactly.
5. **Boot:** pick LoneStar in the Ventoy menu, then choose **boot with persistence** in the second menu. The Station Setup prompt notes "This USB has persistence" and your answers are kept.

**Go-kit rules for a persistent stick**
- **Don't install kernel updates** on a persistent live stick (in Update Manager, skip anything named `linux-image`/`linux-generic`). The ISO's boot files don't change, and a kernel mismatch can stop it booting. App updates are fine. To update the kernel, build a new ISO and copy it over; keep `persistence.dat`.
- A USB 3 stick or a small USB SSD makes a big difference. Persistence on a slow stick is sluggish.
- Ventoy can hold several ISOs, so it's worth keeping a second copy (or stock Mint) on the same stick as a fallback.
- Keep a printed copy of the E-Comm Quick Reference in the go-kit bag too.

## 7. Using LoneStar Shack (radio mode ↔ daily driver)

**Menu → Radio & E-Comm → LoneStar Shack**, or the **LoneStar Shack** icon on the desktop. To go back to daily-driver mode, double-click **Stop LoneStar Shack** (red stop-sign icon) on the desktop. It shuts down every radio program and closes the "Shack is ON" window. Both icons are put on every user's desktop on first login. If you delete them they stay deleted; to get them back, right-click LoneStar Shack in the menu → *Put Shack icons on the desktop*.

**Plug and play.** Plug the radio in by USB, switch it on, then open the Shack. Each time it starts it shows *"Looking for your radio…"* for a few seconds and finds:
- **The radio and its CAT port.** Icom IC-7300 / IC-705 / IC-9700 / IC-7610 / IC-7100 are recognised from the USB cable alone. For any other radio it asks **once** ("Which radio is this?" – start typing to search) and remembers the answer for that cable.
- **The CAT speed.** It tries 115200, 38400, 19200, 9600 and 4800 baud until the radio answers.
- **The radio's sound card.** This covers USB Audio CODEC (Icom/Yaesu/Kenwood/SignaLink) and C-Media (Digirig and CM108 cables).
- **PTT.** CAT if the radio answers. Otherwise the RTS line on a Yaesu "Standard" port or a Digirig, or CM108 GPIO. VOX is the last resort.

Direwolf's config and Wine's COM ports are rewritten to match each time. Plug in a different radio and the Shack picks it up automatically. To start over: `lonestar-radio-detect --forget`; to see what it found: `lonestar-radio-detect --show`.

Tested assumption: a radio with a built-in USB port (IC-7300 class, FT-991A, FT-710, TS-590/890…) or a Digirig / SignaLink interface. Old radios on a plain USB-serial cable also work. You'll just be asked the model once.

1. Pick a profile:

   | Profile | Starts |
   |---|---|
   | Winlink Express + VARA HF | VARA HF, Winlink Express |
   | Winlink Express + VARA FM | VARA FM, Winlink Express |
   | Winlink HF with VARA (Pat) | VARA HF, Pat |
   | Winlink HF with Mercury | rigctld, Mercury, Pat |
   | Winlink HF with ARDOP | rigctld, ARDOP, Pat |
   | Winlink / packet on VHF | Direwolf + AX.25, Pat |
   | FM packet | QtSoundModem, QtTermTCP |
   | HF packet (300 baud) | rigctld, QtSoundModem, QtTermTCP |
   | Winlink VHF/UHF with VARA FM | VARA FM, Pat |
   | FT8 / FT4 | rigctld, WSJT-X, QLog, Band Conditions |
   | JS8Call messaging | rigctld, JS8Call, QLog, Band Conditions |
   | NBEMS | rigctld, fldigi, flmsg, flamp, QLog |
   | General HF operating | rigctld, QLog, Band Conditions, VOACAP |
   | APRS | Direwolf, YAAC |
   | SDR listening | GQRX |
   | Custom | whatever you ticked last time |

2. Untick or add programs (only installed ones are listed), then click OK.
3. A small **"Shack is ON"** window stays open. It shows the radio found (e.g. *Icom IC-7300 · 115200 baud · sound card CODEC*) and, for Wine apps, which COM ports they got. Press **Shut down shack**, or just close the window, and **every** radio program stops.

**How the shutdown works:** every program is started inside one systemd user slice (`lonestar-shack.slice`). Stopping the slice kills the programs and everything they started: jt9 decoders, Wine's wineserver, Pat's web server and kissattach. After that the Shack takes down the AX.25 port, stops the VARA Wine prefix, and sweeps for any known radio program you opened yourself outside the Shack. Ordinary apps (browser, office, music) are never touched.

Other ways to stop it:
- Right-click LoneStar Shack in the menu → **Stop Shack**
- Menu → Radio & E-Comm → **Stop Shack**
- Terminal: `lonestar-shack --stop`, or check with `lonestar-shack --status`

**Logs:** `~/.local/state/lonestar/logs/<program>.log`

**Who gets the radio port.** Only one program can open a serial port, so the Shack picks automatically:
- **Linux apps** (WSJT-X, JS8Call, fldigi, QLog, Mercury): the Shack starts `rigctld` on port 4532 whenever a radio answered, even in *Custom*, and all of them share it. WSJT-X and JS8Call are pre-set to *Hamlib NET rigctl → localhost:4532*. In fldigi and QLog choose Hamlib NET rigctl / `127.0.0.1:4532`. In WSJT-X/JS8Call set **PTT method = CAT** the first time.
- **Wine apps** (VARA HF/FM, Winlink Express): these open the radio directly through COM ports, so `rigctld` and flrig are left off in that session (the ON window says so).
- **flrig** also opens the port itself, so it's left off whenever rigctld is running.
- If some other program is still holding the port, the Shack says which one (e.g. *"/dev/ttyUSB0 held by minicom (pid 4211)"*) and offers to stop it.

---

## 8. Conky panel, logging and propagation

**Conky panel** (starts at login, top-right the first time). It's now a **normal window with a title bar: drag it anywhere** and it reopens in the same place next login (the position is saved every few seconds). Right-click **LoneStar Panel On/Off** in the menu for *Pin to desktop* (no title bar, sits behind windows, like before), *Movable window*, or *Move back to top-right corner*. Terminal: `lonestar-conky --pin`, `--window`, `--reset`, `--stop`.
- **RADIO:** the radio last found and whether it's plugged in right now.
- **MODE:** blue **DAILY DRIVER** when no radio programs are running. Amber **RADIO MODE** plus the profile name and running apps while the Shack is on. It flips back the moment you shut the Shack down.
- **TIME:** big **Zulu (UTC)** clock for logging and nets, with local time, day and time zone under it.
- **BANDS:** solar flux, A and K index, and each HF band group coloured green/yellow/red for current day or night conditions. Refreshes every 30 minutes; shows the last report with its age when offline.
- **SYSTEM:** CPU % and load, CPU temperature (if the machine reports it), RAM, swap, disk, battery (if present), network interface, IP, download/upload speed, and the top 3 processes.
- Turn it on/off: Menu → Radio & E-Comm → **LoneStar Panel On/Off**. To customize it for one user, copy `/etc/lonestar/conky.conf` to `~/.config/lonestar/conky.conf` and edit; that copy wins.

**Logging: QLog.** Open it from the menu or the Shack.
1. Settings → Station Profile: enter callsign, grid, rig and antenna.
2. Settings → Rig: choose **Hamlib NET rigctl**, host `localhost`, port `4532`. It then shares the Shack's rigctld with WSJT-X/JS8Call.
3. Settings → WSJTX: enable UDP (port 2237). Every FT8/JS8Call QSO is logged automatically.
4. Add LoTW (needs TQSL, installed), eQSL, Club Log or QRZ.com credentials to upload.
5. QLog is installed from its author's PPA (`ppa:foldyna/qlog`). If that PPA has no build for your Mint base yet, the build report says so; use CQRLOG or KLog instead (both preinstalled), or `flatpak install flathub io.github.foldynl.QLog`.
- **CQRLOG** asks to set up its own MariaDB database on first launch (choose the local database). **TLF** is a terminal contest logger.

**Propagation**
- **Band Conditions** (menu, or `lonestar-prop` in a terminal) shows the current N0NBH/hamqsl.com solar report and band table. **Open VOACAP** jumps to the predictor.
- **VOACAP** (Menu → Radio & E-Comm → **VOACAP Propagation**). The build installs Ubuntu's own voacapl + pythonprop packages (Ubuntu 24.04 doesn't carry them, so it uses the newest build that fits, checked with apt first). If that fails it compiles them from source, with the flags today's gfortran needs. First start sets up your `~/itshfbc` data folder automatically. If VOACAP is missing on a machine, the menu item offers to install it (`sudo lonestar-voacap-install`) or opens voacap.com. Using it: enter your location and the far end, pick a month and power, and get a reliability chart by hour and frequency. That's the best tool for "which band reaches Austin–Houston at 2 a.m.?" and for planning HF net frequencies. It works fully offline.
- **Gpredict** for satellite passes (ISS APRS, FM birds).

## 9. Navigation maps (Garmin GPS + QMapShack)

**Menu → Radio & E-Comm → Navigation Maps** (also offered in Station Setup and the Offline Pack). Everything is free OpenStreetMap data, downloaded after install, so the ISO stays small. **Every map works both on a Garmin GPS and in QMapShack on the PC**, because QMapShack reads the same Garmin `.img` files the units use. Files go to `~/Offline/maps/garmin`.

| Choice | What you get | Best for | Size / updates | License |
|---|---|---|---|---|
| **Map by state/region** (Userbeam) | A ready-made `…_gmapsupp.img` (e.g. `texas_gmapsupp.img`), checksum-verified after download | Garmin handhelds (eTrex, GPSMAP, inReach), car units, **and QMapShack** | Texas 563 MB; weekly | ODbL (OpenStreetMap) |
| **USA car navigation** (GMapTool "USA OSM Auto") | Routable maps in 8 US regions; **South Central = TX, OK, AR, LA** | Garmin nüvi / Drive car units (turn-by-turn on OSM roads), **and QMapShack** | 0.6–1.3 GB per region; monthly | CC BY-NC 4.0: free for personal use |

**Putting a map on a Garmin**
1. Plug the Garmin in by USB (pick *mass storage* on the unit if it asks), or put its microSD card in the PC.
2. **Navigation Maps → Copy downloaded maps to a Garmin / SD card** (or right-click the menu item → *Copy maps to Garmin*).
3. Pick the maps, then the drive. It checks free space and copies Userbeam maps to the `Garmin` folder and GMapTool maps to the `Map` folder (where those units expect them).
4. **Eject** the drive before unplugging. On the unit: Setup → Map → Map Info / Select Map, then tick the new map.
- Older Garmins only read a file named exactly `gmapsupp.img`. Rename it on the card if the map doesn't appear. A microSD card keeps the unit's internal memory free.
- These OSM maps don't replace Garmin's own maps. You can switch between them on the unit.

**Using the maps on the PC (QMapShack)**
- First time only: QMapShack → File → **Setup Map Paths** → add `~/Offline/maps/garmin`, then tick the map in the Maps panel. New maps downloaded later appear there automatically.
- QMapShack shows Garmin maps with its own simpler styling, so they won't look exactly like the GPS screen, but all the roads, trails, names and points of interest are there.
- Turn-by-turn routing on these maps happens **on the Garmin unit**. On the PC, QMapShack plans routes with BRouter (below) and shows the Garmin map underneath.
- Mapsforge `.map` files are **not** used: QMapShack can't open them without an extra local map server.
- GPS position: plug in a USB GPS. `gpsd` (installed) feeds QMapShack, FoxtrotGPS and **Grid Square Tool → GPS**.
- Offline route planning: QMapShack's routing panel can set up **BRouter** and download routing data for your area once; after that, routes work with no internet. Routes and tracks can be sent to a Garmin as GPX.

## 10. VARA, Mercury, Direwolf and AX.25 notes

**VARA HF / VARA FM**
- VARA is proprietary software by EA5HVK. It can't legally be put inside the ISO, so each user installs it once: **Menu → Install VARA HF / FM**. Download the setup .zip files from rosmodem.wordpress.com first. The helper builds a 32-bit Wine prefix (`~/.wine-vara`), adds the VB6 runtime and PDH libraries with winetricks, and runs the installers.
- The free version works at reduced speed; a license key unlocks full speed.
- VARA's CPU gauge doesn't work under Wine. That's harmless.
- Always launch VARA from the Shack so it shuts down cleanly.

**Winlink Express**
- **Menu → Install Winlink Express**, or tick it in Station Setup's extras. It downloads the newest installer from downloads.winlink.org and installs it into the same 32-bit Wine setup as VARA (`~/.wine-vara`).
- It installs Microsoft .NET 4.8 with winetricks (downloaded from Microsoft), plus the VB6 and C++ runtimes. That's the setup Linux Winlink users report works best, forms included. Allow **10–20 minutes**, mostly for .NET.
- Faster alternative: `lonestar-winlink-setup --mono` uses the preinstalled Wine Mono instead of .NET. It sets up in a couple of minutes, but some forms or features may not work. You can re-run without `--mono` later.
- If the automatic download fails (site change, no internet), it asks you to pick an installer you downloaded yourself from winlink.org/WinlinkExpress.
- First run: enter your callsign and Winlink password. Under Settings → VARA TNC, use host `127.0.0.1` port `8300`, and **untick "Automatically launch VARA"** so the Shack starts VARA for you.
- **COM ports – always the same two:**

  | Wine port | Is | Use it for |
  |---|---|---|
  | **COM1** | the radio's CAT port (found automatically) | Winlink Express → *Radio Setup* → Serial port **COM1**, baud as shown in the Shack window. VARA → *SoundCard/PTT* → **CAT** on COM1 |
  | **COM2** | the PTT port, if the interface has one (Yaesu "Standard" port, Digirig) | VARA → PTT → **COM2, RTS** |

  Set those once. Whatever `/dev/ttyUSB*` number Linux gives the radio today, COM1 and COM2 follow it.
- **Why earlier versions said "COM port in use":** two causes. Wine replaced the old port links on start-up, so they pointed at the wrong device. And rigctld was holding the real port at the same time. Now the ports are set in Wine's registry (`HKLM\Software\Wine\Ports`, the supported way), and rigctld is kept off while Wine apps run. Redo by hand: `lonestar-wine-comports`.
- Always start it from the Shack (profiles *Winlink Express + VARA HF/FM*), so Winlink Express, VARA and Wine all close together.

**Wine Mono and Wine Gecko**
- Each Wine release expects one specific Wine Mono version (.NET replacement) and Wine Gecko version (HTML engine). The build reads which ones the installed Wine wants, falling back to the pairings in Wine's release notes (Wine 9.0 on Mint 22.x → Mono 8.1.0), and installs them from dl.winehq.org into `/usr/share/wine/mono` and `/usr/share/wine/gecko`. New Wine setups pick them up silently, without "Install Mono?" pop-ups or a per-user download.
- What was installed is recorded in `/etc/lonestar/wine.conf`.
- To force a version, set `WINE_MONO_VERSION=8.1.0` (or `no`) in `lonestar.conf`.
- Microsoft .NET (installed for Winlink Express) replaces Wine Mono **inside that one Wine setup only**. That's normal.

**Mercury HF modem**
- Mercury is an open-source HF modem from Rhizomatica's HERMES project. Its TNC speaks the VARA protocol on TCP **8300/8301**, so Pat can use it through its VARA HF transport.
- Because they share port 8300, **Mercury and VARA can't run at the same time**. The Shack warns you and drops VARA if you tick both.
- Its config is copied to `~/.config/lonestar/mercury.ini` on first start. Edit the sound card and radio settings there.
- Rhizomatica's own .deb packages are for Debian 13 only, so LoneStar compiles Mercury from source (headless; the GUI isn't built).

**ARDOP HF modem (ardopcf)**
- Open-source HF Winlink modem. Pat talks to it on TCP **8515**; its web control panel (waterfall, levels) is at **http://localhost:8514** while it runs.
- The Shack starts it with your radio's sound card. Push-to-talk: if the radio has a separate PTT port (Digirig, Yaesu "Standard" port), ARDOP keys it with RTS. Otherwise Pat keys the radio through rigctld. The Shack sets Pat's config to match, so only one of them ever keys.
- Connect from Pat: `pat connect ardop:///W5XYZ` or pick ARDOP in Pat's web page.
- Built from source (github.com/pflarue/ardop); the prebuilt Linux release is the fallback.

**QtSoundModem + QtTermTCP (packet)**
- QtSoundModem is G8BPQ's Linux version of the UZ7HO SoundModem: a software TNC for **1200 baud FM packet** and **300 baud HF packet** (plus IL2P). Other programs reach it on **AGW port 8000** and **KISS port 8100**.
- QtTermTCP is a packet terminal for BBSes and nodes. In *Setup → AGW Setup*, host `127.0.0.1`, port `8000`.
- First start: in QtSoundModem open **Settings → Devices** and pick the radio's sound card (the USB Audio CODEC). Set **PTT** to the radio's serial PTT port (RTS) or to *Hamlib*, `127.0.0.1:4532` (the Shack's rigctld). Then **Settings → Modems**: *AFSK AX.25 1200bd* for FM, *BPSK/AFSK 300bd* for HF. Its settings are kept in `~/.config/lonestar/qtsoundmodem/`.
- QtSoundModem and Direwolf both use AGW port 8000 and the same sound card, so the Shack runs only one. If you tick both, Direwolf is left off.
- Both are built from G8BPQ's source on GitHub; his prebuilt 64-bit Linux binaries are the fallback.

**Direwolf + AX.25**
- `~/.config/lonestar/direwolf.conf` (1200 bd, your callsign) is rewritten every time the radio is detected, with the right sound card (`ADEVICE`) and PTT (rigctld, RTS, CM108 or VOX). You normally never edit it.
- When the Shack starts Direwolf, it also attaches the kernel AX.25 port **`radio`** as `CALL-10`. A sudo rule lets members of the `dialout` group do this without a password, and only for that one helper command.
- Pat over packet: `pat connect ax25:///W5XYZ-10`. Or use the AGW (8000) / KISS (8001) ports from other apps.

---

## 10b. FM, Winlink server, mesh and maps (1.6.4)

**Radios.** Plug in a radio and open the Shack; it names what it found. If two are plugged in, use Shack > Choose radio. Each radio's settings are remembered, so swapping a shack rig for a truck rig needs no setup. For an HF and an FM radio together: Shack > "Use an HF and an FM radio at the same time". FM data jacks at 9600 baud: `lonestar-radio-detect --baud 9600`.

**Winlink server.** Profiles: `p2p-hf`, `p2p-fm` (Pat listening), `bbs` (Direwolf + LinBPQ; web page on port 8008, login in ~/.config/lonestar/linbpq/LOGIN.txt), `rmsrelay`. An RMS gateway on the Winlink network needs sysop approval from Winlink first.

**VarAC / VARA Terminal / RMS Relay.** Menu > Wine apps setup. VARA programs are licensed separately; only one program may use the VARA modem at a time.

**Data2G + Ragtime.** Open-source HF modem on ports 8300/8301 (VARA-compatible, so Pat can use it). Do not run it together with VARA HF.

**Reticulum MeshChat.** Installed from github.com/liamcottle/reticulum-meshchat at build time (INSTALL_MESHCHAT=yes). If the download fails the build continues without it.

**Maps.** Organic Maps from Flathub; on first start it offers to download your state/country. Nothing is preloaded.

## 10c. Updating an installed system without a rebuild (1.6.5)

Between kits, fixes to the LoneStar programs (Shack, radio detection, Wine apps setup, menu entries) can be applied to an installed system:

```
unzip lonestar-nix-kit-<version>.zip && cd lonestar-nix
sudo bash lonestar-patch.sh --check      # what would change
sudo bash lonestar-patch.sh              # apply, with backups in /var/backups/lonestar-patch
sudo bash lonestar-patch.sh --rollback   # undo the last patch
```

It does not download or install programs (Wine, VARA, Pat, Data2G, MeshChat ...); the `--check` output lists any the kit expects that are missing. Those need a rebuilt ISO or a manual install.

**VarAC by hand:** `cp -r ~/Downloads/VarAC_V*/ ~/.wine-vara/drive_c/VarAC`, then reopen the Shack.

## 10d. PACTOR modems (1.6.5)

Run **PACTOR modem setup** from the menu (or in the Shack: *Set up a PACTOR modem*). Pick your modem, its USB port, speed and how the radio is controlled. LoneStar saves it (PACTOR_* in `~/.config/lonestar/station.conf`) and maps the modem to **COM3** in the Wine prefix.

In **Winlink Express**: Open Session > *Pactor*; Pactor TNC Setup: modem type, serial port **COM3**, the speed you chose. Radio Setup: if the modem's radio cable controls the radio, choose the modem as controller; with a separate CAT cable use your radio on **COM1**. Start it from the Shack profile *Winlink over PACTOR (Winlink Express)*.

**Pat** has a PACTOR driver for SCS PTC modems (PTC-II family tested by its authors; the P4dragon is untested there). Profile *Winlink over PACTOR (Pat, experimental)*; connect with a `pactor:///CALLSIGN` address. Pat's driver has no listen mode.

Remove a modem: `lonestar-pactor-setup --forget`. Default speeds are suggestions (SCS USB modems mostly ignore the serial speed; serial-port PTCs usually 38400); if Winlink Express says it cannot reach the modem, match its speed to the modem's own setting.

## 10e. LoneStar Log (1.6.7)

**Start it:** Menu > *LoneStar Log*, or in the Shack pick *Logbook only* (it also starts the radio-control program so frequency and mode can be read). The first time, Settings opens: enter your callsign and grid square (they are filled in from the Station Setup if you did that).

**Logging.** Type the callsign: the country, CQ zone, distance and beam heading appear at once, the globe turns to show the path, and it says if you have worked that station before (and on which band and mode). With **follow radio** ticked, frequency, band and mode (and a sensible RST) come from the radio; a data mode such as USB-D/PKTUSB is logged as the digital mode chosen in Settings (default FT8). Date and time are UTC and follow the clock until you edit them. Enter saves.

**FT8/FT4 and WSJT-X.** Contacts that WSJT-X logs appear in LoneStar Log by themselves (it listens on 127.0.0.1 port 2237, WSJT-X's default "UDP Server"). Only one logbook program can own that port, which is why the Shack profiles start LoneStar Log in place of QLog.

**The globe.** Drag to turn it; *Path* turns it to the selected path, *Home* to your station. The path is the shortest great-circle route between the two stations, not a prediction of what the band will do. The dark side is night (from the UTC clock). A contact is placed from its grid square when you have one, otherwise from its callsign prefix (a country-level position, from a 2019 DXCC table: new prefixes and special-event calls fall back to the nearest match or stay off the globe).

**QRZ.com.** In your QRZ logbook: *Settings > API Key*; paste it in LoneStar Log's Settings (it is stored only on this computer, readable only by you). *QRZ ↑* then uploads every contact not sent yet; contacts QRZ already has count as done. QRZ's logbook API needs an account that allows it and a logbook for the same callsign.

**LoTW.** LoTW needs TQSL (installed with LoneStar) set up once: run *Open TQSL* in Settings, load your callsign certificate, create a **Station Location**. Pick that location in Settings. *LoTW ↑* then signs and uploads everything not sent yet through TQSL. If your certificate has a password, TQSL asks for it.

**Your data.** `~/.local/share/lonestar-log/log.db` (copy it to back up). *Export ADIF* gives a standard file any logger reads; *Import ADIF* brings in logs from QLog, CQRLOG, WSJT-X's wsjtx_log.adi and others (contacts already in the log are skipped). Settings are in `~/.config/lonestar-log/`.

**Troubleshooting.** *radio: no radio control* = the Shack's radio-control program is not running (start a profile with the radio, or type the frequency yourself). Nothing from WSJT-X: in WSJT-X > Settings > Reporting, UDP Server must be `127.0.0.1` port `2237`, and LoneStar Log's Settings must have the WSJT-X option ticked.

## 10f. Winlink Express packet with a sound modem (1.6.7)

Winlink Express has no built-in sound modem, so packet uses an external KISS modem over TCP. Shack profiles `wlx-packet` (Direwolf, KISS port 8001) and `wlx-qsm` (QtSoundModem, KISS port 8100) start the modem, then Winlink Express.

In **Winlink Express**: Open Session > *Packet Winlink*; Packet TNC Setup: TNC Type **KISS**, Model **NORMAL** (not ACKMODE: Direwolf answers `KISS Invalid command 12` and Winlink Express fails), Serial Port **TCP**, address **127.0.0.1**, port **8001** (Direwolf) or **8100** (QtSoundModem). Set the TNC baud to 1200, or 9600 for a 9600 data jack (match `MODEM` in the Direwolf config). Radio Setup: *None* if the radio is keyed by the sound-card interface; use COM1 only for CAT tuning. Wine reaches the host's loopback, so no extra network setup is needed. The reminder appears once per modem (`~/.config/lonestar/seen-wlx2-*`).

## 10g. LoneStar CW (1.6.7)

`/usr/share/lonestar/cw/lscw.py` (Python standard library only) with `lonestar-cw` as the launcher; it listens on 127.0.0.1:8091 (`LSCW_PORT`) and keeps settings in `~/.config/lonestar-cw/settings.json`.

**Receive.** `parec` supplies 8 kHz audio; a Hann-weighted Goertzel filter at the chosen tone (default 700 Hz) gives the key state every 10 ms; the dot/dash/gap lengths set the speed automatically (or fix it in Settings). *Find tone* scans 350-1100 Hz for the strongest steady tone. Dot/dash sorting: the last 48 key-down lengths are split into a short and a long group (k-means), and the line between them is the dot/dash threshold; an element within 20% of that line marks its letter unsure (shown as MARK + character, `\\x01X`, in the text stream). Tone following nudges the filter 2 Hz per 10 ms toward the stronger side (limit +-150 Hz from the set tone). Filter width sets the Goertzel window (Narrow 40 ms, Normal 25 ms, Wide 15 ms). The first 0.3 s after listening starts is spent learning the noise level. Word help (`suggestions()`): for a word that is not a known CW word or valid callsign, it tries letters whose Morse differs by one dot or dash (at most two letters changed) and offers words from a short list, or a callsign shape after DE/CQ/TEST.

**Send.** Settings > How to send: *practice* plays a sidetone (`pacat`) and never transmits; *rig* sets `L KEYSPD` and sends text with rigctld's `b` command in 24-character pieces, `\stop_morse` on Stop (needs the radio in CW mode and break-in on; depends on Hamlib support for the model); *serial* raises and lowers DTR or RTS on the port you choose (set the radio's PC KEYING / USB KEYING menu to match, and do not use the PTT port); *audio* keys PTT with `T 1`/`T 0`, plays a shaped tone and needs USB mode (transmitted pitch = dial + tone). Transmitting by any radio method needs *Arm transmit* first (server side, 10 minutes of inactivity disarms it).

**Test keying** (header button, `/api/test-key`) keys the radio for about a second and reports each step: for the radio keyer, whether rigctld is connected, the radio's mode and Hamlib's reply to `b TEST`; for DTR/RTS, the port's DTR/RTS line states read back before, during and after (so a driver that refuses to move the line is told apart from a radio that is not listening to it). It needs *Arm transmit*.

The page only answers to 127.0.0.1/localhost, and every change needs the `X-LSL: 1` header (same protection as LoneStar Log). *Log QSO* posts mode CW and the rig's frequency to LoneStar Log on port 8090.

## 11. Branding: what's stripped and what isn't

**Replaced with LoneStar art:** wallpapers (every image under Mint's background folders), the menu button and all `linuxmint`/`mint-logo` icons, the Mint Welcome screen (disabled), the login screen background and logo, the Plymouth boot splash, the GRUB background, the ubiquity installer slideshow images (Mint 22), and the OS name shown by System Info, `neofetch` and `/etc/issue`, the live installer icon (**Install LoneStar \*Nix**), and the live session login (`lonestar@lonestar` instead of `mint@mint`).

**How:** files owned by Mint packages are swapped with `dpkg-divert`. Mint updates install *their* version beside the diverted path instead of overwriting yours, so the branding survives updates. Wallpaper packages are removed outright, but only when removing them won't pull out a Mint meta-package.

**Deliberately left alone:**
- `ID=linuxmint` in os-release and `/etc/lsb-release`. Update Manager, Software Sources and the installer all check these, and changing them breaks updates.
- **GRUB menu text** ("Linux Mint"). It comes from `/etc/lsb-release`, and on UEFI systems the distributor name can affect the EFI boot folder and Secure Boot. Rename it only if you're comfortable testing Secure Boot.
- Mint's own tools (Update Manager, Software Manager) still say "Linux Mint" in their windows.

If you plan to **distribute** LoneStar *Nix publicly, read Linux Mint's trademark guidance first, and say clearly that it's an unofficial Mint-based remix. The author of this kit is not affiliated with Linux Mint and does not work for it; keep that statement with any copy you share.

---

## 12. Customizing

- **Add or remove apps:** edit the lists in `packages/` (one package per line, `#` for comments). A package that's missing from the current Ubuntu base is skipped and noted in the report; it never breaks the build.
- **Turn whole sections off:** set `INSTALL_SDR=no` and so on in `lonestar.conf`.
- **Add an app to the Shack:** add a line to the `APPS=(…)` list in `overlay/usr/local/bin/lonestar-shack`:
  `"key|Label shown in the list|exec program-name|command -v program-name"`
  Add its process name to `RADIO_PROCS` so the shutdown sweep catches it, and add the key to any profile in `PROFILES=(…)`.
- **Artwork:** the SVG sources are in `art/`. Re-render with `rsvg-convert` into `overlay/usr/share/lonestar/branding/`, keeping the same filenames.
- **Theme:** Mint-Y-Dark-Blue by default. Change `THEME_*` in `lonestar.conf` and `zz_lonestar.gschema.override`.

---

## 13. Troubleshooting

| Symptom | Fix |
|---|---|
| "Installer crashed" at *Almost finished copying files*; syslog shows `plugininstall.py … Refusing to initialize GTK+` | Mint's installer slideshow is missing. Kits before 1.6.3 removed it. Rebuild with 1.6.3 or later. To install from an older ISO without rebuilding, run this on the live USB first, then start the installer: `sudo mkdir -p /usr/share/ubiquity-slideshow/slides && echo '<html><body style="background:#000"></body></html>' \| sudo tee /usr/share/ubiquity-slideshow/slides/index.html` |
| Installer crashes near the end; syslog shows *"grub-probe: error: cannot find a GRUB drive for /dev/sdX2"* | The boot loader step failed, usually because the install was started from a Ventoy stick (see 6.2). Write the ISO directly to a stick with USB Image Writer and install again. Run `lsblk -o NAME,SIZE,TRAN,FSTYPE,LABEL` first: if `sdX` is the USB stick, that's the cause. Use **Erase disk** or, under *Something else*, set *Device for boot loader installation* to the hard drive (e.g. `/dev/nvme0n1` or `/dev/sda`), never the USB. |
| Baofeng/CH340 cable shows up then vanishes | brltty grabbed it. LoneStar removes brltty by default; if you kept it, `sudo apt remove brltty` |
| Radio serial port busy right after plugging in | ModemManager probing it. LoneStar masks it; re-enable with `sudo systemctl unmask ModemManager` if you need mobile broadband |
| Shack says "no radio cable found" | Plug the radio in and switch it on *before* opening the Shack. `ls /dev/serial/by-id/` should list it; if it doesn't, try another USB cable/port (charge-only cables have no data wires) |
| Radio found but "no CAT answer" | Radio switched on? Icom: Menu → Set → Connectors → CI-V → **USB Echo Back OFF**, CI-V USB baud **Auto**. Yaesu: CAT RATE in the menu (it'll be found at any speed). Then `lonestar-radio-detect --forget` and restart the Shack |
| It picked the wrong radio model | `lonestar-radio-detect --forget`, restart the Shack, pick the right one |
| VARA / Winlink Express: COM port in use | The Shack window names the program holding the port and offers to stop it. If it's an old Wine still running: `WINEPREFIX=~/.wine-vara wineserver -k` |
| Boot stops with **"you need to load the kernel first"** (other ISOs on the same stick boot) | The ISO's boot kernel is the problem, not the stick. Version 1.6 keeps Mint's original kernel for the live USB. In Cubic **Options → Kernel**, pick the one named in the build report (*"Live kernel: …"*). Check the finished ISO: `xorriso -indev lonestar-nix-1.6.8-amd64.iso -find /casper -exec lsdl` must list `vmlinuz` and an `initrd` | <!-- ver -->
| Live USB terminal still says **mint@mint** | Mint's boot lines say `username=mint hostname=mint`, and they win. Run `bash lonestar-cubic-boot.sh <project folder>` on the host (step 4.2.7), then **Generate** again. No rebuild needed. To test once without regenerating: at the boot menu press **e**, change both to `lonestar`, press **F10** |
| Panel window won't remember its spot / got lost off-screen | `lonestar-conky --reset`. Position saving needs `xdotool` (installed) |
| Update Manager / `apt update` errors about **cdrom** or "LoneStar *Nix" media | The installer adds the install USB as a package source. LoneStar switches it off at every boot, installed or live/persistent (`lonestar-apt-clean.service`); run `sudo lonestar-apt-clean` to do it now |
| Direwolf: `Could not open audio device plughw:CARD=...,DEV` then the usage text | Direwolf cuts the sound card name at 29 characters, which dropped the `=0` from long card names such as `AllInOneCable`. LoneStar writes the short form (`plughw:AllInOneCable,0`) into `~/.config/lonestar/direwolf.conf` |
| "Permission denied" on /dev/ttyUSB0 | Re-run Station Setup (it adds you to `dialout`), then log out and back in |
| Decodes but can't transmit | Check PTT method (CAT vs VOX vs RTS) in the app; confirm rigctld is in the Shack list; `rigctl -m 2 -r localhost:4532 f` should print a frequency |
| No audio / ALC pumping | `pavucontrol` → set the radio sound card input/output levels; keep ALC at zero for digital modes |
| Shack window says nothing started | Read `~/.local/state/lonestar/logs/`; run the program from a terminal to see errors |
| Garmin doesn't show the new map | Eject properly before unplugging; on older units rename the file to `gmapsupp.img` inside the `Garmin` folder; enable it in Setup → Map → Map Info |
| Map download fails or list is empty | The map sites change their pages now and then. The tool then opens the site in your browser to download by hand; put files in `~/Offline/maps/garmin` and use *Copy to Garmin* |
| Winlink Express setup fails or hangs on .NET | Read `~/.local/state/lonestar/logs/winlink-setup.log`. Re-running is safe. If .NET keeps failing, use `lonestar-winlink-setup --mono` |
| Winlink Express says Windows version not supported | The installer pins it to Windows 10. Change it in `WINEPREFIX=~/.wine-vara winecfg` → Applications → *RMS Express.exe* (try Windows 8.1) |
| Wine still asks to install Mono | Check `/etc/lonestar/wine.conf`. If `WINE_MONO` is empty, set `WINE_MONO_VERSION` in `lonestar.conf` and re-run module `35-wine-vara` |
| Pat can't reach VARA/Mercury | Only one modem at a time on port 8300; start the modem before connecting |
| SDR++ missing | No nightly build for this Ubuntu base yet. Use GQRX, or rebuild later with `INSTALL_SDRPP=yes` |
| VOACAP doesn't open | Open **Menu → Radio & E-Comm → VOACAP Propagation**. If VOACAP isn't installed it offers **Install VOACAP** (internet + password) or the online voacap.com; if it crashes it shows the error. Build log: `/var/log/lonestar-build/voacap-install.log`. By hand: `sudo lonestar-voacap-install` |
| CHIRP missing | The build tries CHIRP's download archive, then CHIRP's GitHub source. See `/var/log/lonestar-build/chirp.log`. CHIRP's own AppImage from chirpmyradio.com also works |
| Mercury missing | See `/var/log/lonestar-build/mercury.log` on the build chroot; build deps are in `packages/ham-winlink-packet.list` |
| Build seems stuck at "Applying pending upgrades" | It's usually just slow: a fresh ISO's first upgrade downloads a lot and rebuilds boot files. The progress line shows what it's doing; the full log is `/var/log/lonestar-build/apt.log` (from the host: `tail -f <project>/custom-root/var/log/lonestar-build/apt.log`). Set `UPGRADE_SYSTEM=no` to skip it |
| Conky BANDS says "No propagation data yet" | It needs internet once; after that the cached report is shown offline. Test with `lonestar-prop` |
| Conky panel overlaps a desktop icon | Drag it by its title bar, or `lonestar-conky --reset` |
| Menu has no "Radio & E-Comm" folder | Run `cinnamon --replace &` or log out and back in; the menu file is `/etc/xdg/menus/applications-merged/lonestar-radio.menu` |

---

## 14. Moving to Mint 27

When Mint 27 is released, start a new Cubic project with the Mint 27 Cinnamon ISO and run the same kit. Package names are resolved at build time, and anything renamed in Ubuntu 26.04 shows up in the build report so you can update the list. Mint 27 switches to the LMDE-style live installer, so the ubiquity slideshow step no longer applies and the installer launcher has a different name (the kit handles `live-installer*.desktop` too). Check its branding in your VM test.

## 10h. Building Mint's packages from source (1.6.7)

`tools/lonestar-source-build.sh` builds the Mint-written part of the system (Cinnamon, the Mint tools, themes) from Mint's source, rebrands it **in the source**, and publishes your own signed apt repository. The ISO build then installs from that repository. Everything else stays Ubuntu's ready-made packages.

**Status: the script's logic is tested with stand-in tools, and its repack step with the real `dpkg-source`. The full compile has not been run end to end.** Expect to fix a missing build dependency or a wrong package name the first time. Failures are logged per package and do not stop the rest.

**Where to run it:** Linux Mint or Ubuntu 24.04 with about 100 GB free. A VirtualBox VM (4+ cores, 8+ GB RAM, 100 GB disk) keeps your everyday system untouched. Mint's keyring (`/usr/share/keyrings/linuxmint-archive-keyring.gpg`) must be on the machine, which it is on Linux Mint.

```
tools/lonestar-source-build.sh all          # everything, in order (can be stopped and re-run)
tools/lonestar-source-build.sh --dry-run all   # only show the plan
tools/lonestar-source-build.sh build        # just one stage; --only PKG for one package
```

| Stage | What it does |
|---|---|
| host | installs sbuild, mmdebstrap, reprepro and friends (sudo) |
| chroot | makes a clean Ubuntu 24.04 build chroot |
| sources | downloads each package's source (list: `tools/source-build/packages.list`) |
| rebrand | changes "Linux Mint" to LoneStar *Nix in the source, adds `+lonestar1` to the version |
| build | compiles each package in the chroot, in dependency order; a failure is retried once |
| repo | signs and publishes the repository in `~/lonestar-src/repo` (with the source files) |
| iso-prep | prints the two commands that point the ISO build at the repository |

- **What the rebrand changes automatically:** the name in System Reports' code and the Name/Comment lines of launchers. Every other "Linux Mint" is **listed** in `~/lonestar-src/report/<package>.txt` and left alone, because some are checks a program needs. To change one, put a unified diff in `~/lonestar-src/patches/<package>.patch`; it is applied on the next `rebrand` run (use `--force`).
- **Using the repository for the ISO:** serve it (`cd ~/lonestar-src/repo && python3 -m http.server 8080`) and build with `LOCAL_REPO_URL=http://127.0.0.1:8080 bash lonestar-setup.sh` inside Cubic. apt takes the **higher** version of each package: your build (Mint's version + `+lonestar1`) while Mint has not changed it, Mint's own as soon as Mint publishes something newer. So Mint's updates, for example the ones around Christmas, are never held back.
- **Keeping up with Mint:** run `tools/lonestar-source-build.sh all` again before you build the ISO. It re-reads Mint's repository, says `NEW <package>` for anything Mint updated, and rebrands and rebuilds only those packages. Unchanged packages are skipped.
- **In VirtualBox:** it works. Install LoneStar *Nix (or Mint) into the VM's disk rather than running it live, give it 4+ cores, 8+ GB RAM and a 100 GB growing disk, and run the script there; Cubic runs in the same VM. The script allows the build chroot on Ubuntu 24.04 (`kernel.apparmor_restrict_unprivileged_userns`, reset at reboot), checks disk and RAM, and notes that it is inside a VM. Copy the finished ISO out through a VirtualBox shared folder.
- **Ham radio and other added programs:** the script does not touch them. The ISO build gets them exactly where it does today: Ubuntu's and Mint's repositories for the packaged ones, and each program's own GitHub page (Mercury, ardopcf, Ragtime, CHIRP, SDR++, G8BPQ, YAAC) for the downloaded ones. Where those come from is listed in `THIRD-PARTY-NOTICES.md`.
- **License duty:** the `.dsc` files in the repository are the source you owe anyone you give the ISO to (see `SOURCE-OFFER.txt`).

## 10i. Converting an installed Mint system (1.6.8) - NOT TESTED YET

> **Untested.** `lonestar-convert.sh` has only been run against a pretend system in the test suite
> (stand-in package tools and a fake folder tree). It has **never been run on a real Linux Mint
> install**. Try it first in a VM, or take a Timeshift snapshot you know how to restore, and do not
> use it on a laptop you cannot afford to reinstall. The ISO build (section 4) remains the tested way.

For a Linux Mint **22.x Cinnamon** system that is already installed (not a live USB), `lonestar-convert.sh`
does what the Cubic build does, in place, and can undo it:

```bash
cd ~/lonestar-nix
sudo bash lonestar-convert.sh --check       # look only: is this system suitable, what would happen
sudo bash lonestar-convert.sh               # convert (asks first)
sudo bash lonestar-convert.sh --status      # what was converted, when, where the undo data is
sudo bash lonestar-convert.sh --rollback --dry-run   # list what an undo would change
sudo bash lonestar-convert.sh --rollback             # undo (asks first)
```

- **Before it changes anything** it takes a Timeshift snapshot (if Timeshift is installed and set up;
  otherwise it says so and asks) and writes down the packages, files, diverted files and services in
  `/var/backups/lonestar-convert/<date-time>/`. A copy of the script stays in
  `/var/backups/lonestar-convert/tools/`, so the undo works even if you delete the kit.
- **What it installs** is decided by `lonestar.conf`, as for the ISO: ham programs, LoneStar tools,
  menus, radio-cable rules, Station Setup (shown at your next login), the LoneStar name and pictures.
  Updates from Mint keep working (ID and package names stay Mint's).
- **What it does not do:** no system upgrade (update first in Update Manager), no `autoremove`, no
  removal of packages you installed, no changes to your home folder. It refuses a live USB session, a
  system that is not Linux Mint 22.x, a system that is already LoneStar (use `lonestar-patch.sh --all`),
  and less than about 12 GB free (my estimate, not measured).
- **Rollback** removes the packages the conversion added (and stops if that would also remove a
  package you had before), puts the Mint pictures and files back, restores edited files and services,
  and removes added files, **but only files you have not changed since**; those are listed as "left
  alone". It never touches accounts, network settings or certificates. It does **not** downgrade
  packages that were updated while installing, and it leaves your home folder alone.
- **If anything goes wrong**, restore the Timeshift snapshot named *Before LoneStar conversion*
  (Timeshift protects system files, not your home folder).
- Known limits: the undo is checked only in the pretend-system tests; some files outside the folders
  it watches (`/etc`, `/usr/local`, `/opt`, menus, schemas, Mint's program folder) are not covered
  and rely on the snapshot; Wine, VARA and other downloads need internet during the conversion.
