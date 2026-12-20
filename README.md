# LoneStar *Nix build kit

A Linux Mint Cinnamon remaster: daily-driver desktop + ham radio / emergency comms.

> **Not affiliated with Linux Mint.** LoneStar *Nix is an independent, unofficial project. It is built from Linux Mint, but the author is not affiliated with, employed by, or endorsed by Linux Mint or its team. "Linux Mint" and the Mint logo are trademarks of their owners. Do not ask Mint for support with LoneStar *Nix; problems with this kit or ISO are the LoneStar author's to fix.

**Start here: [BUILD-GUIDE.md](BUILD-GUIDE.md)**

Quick version, inside Cubic's chroot terminal:

    cd /root/lonestar-nix
    nano lonestar.conf        # optional: choose what to install
    bash lonestar-setup.sh

Then on the host, before clicking Next in Cubic:

    bash lonestar-cubic-boot.sh ~/lonestar-build   # live user lonestar@lonestar + "LoneStar *Nix" boot menu

In Cubic: Options -> Kernel -> pick the "Live kernel" the build report names, then Generate. Afterwards, on the host:

    bash lonestar-finish-iso.sh ~/lonestar-build   # names it lonestar-nix-<version>-amd64.iso + checksums

## Two ways to build

This repository holds the **recipe**, not the compiled packages or the ISO. There are two ways to use it.

**Path 1: compile Mint's own packages from source (how 1.6.8 was built)**

Needs a Linux Mint 22.3 machine (a VM is fine), about 100 GB free (the script itself says 100 GB), and several hours for the compile.

1. Build the packages. This downloads Mint's source, rebrands it, compiles it with sbuild and signs a local apt repository in `~/lonestar-src/repo`:

       bash tools/lonestar-source-build.sh all

   The first run asks you to install a few tools and tells you what is missing. Packages that finish are remembered, so a stopped run resumes. The full steps and the fixes for known problems are in BUILD-GUIDE.md, section 10h.
2. Serve the repository (leave this running):

       cd ~/lonestar-src/repo && python3 -m http.server 8080

3. In Cubic's chroot terminal, run the setup with the repository switched on, then finish as in the quick version below:

       LOCAL_REPO_URL=http://127.0.0.1:8080 bash lonestar-setup.sh

**Path 2: use Mint's prebuilt packages (no compile)**

Skip steps 1 and 2. In Cubic's chroot terminal run the setup without `LOCAL_REPO_URL`:

    bash lonestar-setup.sh

The result is the same LoneStar *Nix (programs, branding, Shack, radio settings), but Mint's own parts (Cinnamon, Nemo, the mint tools) are Mint's binaries, not ones you compiled.

Things to know:
- A source build is not byte-for-byte repeatable. It compiles the newest source Mint publishes on the day, and some programs (VARA, Winlink and other ham tools) are downloaded from their own sites during the build.
- `slick-greeter` is not rebuilt (Mint's version needs a package Ubuntu 24.04 does not have), and each package's own self-tests are skipped by default (`--run-tests` turns them on).
- To keep an exact build, keep `~/lonestar-src/repo` with the ISO. With it you can build the same ISO again without compiling.
- The kit targets Linux Mint 22.3 (Ubuntu 24.04). Mint 27 will need a new version of the kit.

Layout
- `lonestar.conf`: build switches
- `lonestar-setup.sh`: runs every module in `modules/` in order
- `lonestar-cubic-boot.sh` (host): sets the live boot lines and menu name in the Cubic project
- `lonestar-finish-iso.sh` (host): names the ISO and writes checksums
- `lonestar-convert.sh`: turn an *installed* Mint 22.x system into LoneStar, with `--check` and `--rollback` (**untested on a real system**, see BUILD-GUIDE 10i)
- `modules/`: 00 prep · 10 daily · 20 digital modes · 25 logging + propagation · 30 Winlink/packet/Mercury/ARDOP/QtSoundModem · 35 Wine for VARA · 40 SDR/CHIRP · 50 offline · 60 overlay + system fixes · 70 strip Mint art · 90 cleanup
- `packages/`: package lists (missing packages are skipped and reported)
- `overlay/`: files copied into the image (LoneStar Shack, setup wizard, tools, menus, Conky, branding, boot splash)
- `art/`: SVG sources for logo, wallpaper, GRUB and wordmark

## New in 1.6.8

- Converter fix: the "[y/N]" question was invisible (sent to /dev/null), so the converter looked frozen. It now shows the question.
- The "Linux Mint" pictures and list entries no longer show in Backgrounds (Mint's picture lists are moved aside); the eagle wallpaper is listed.
- New desktop background: a bald eagle on a cross at sunrise with the American flag (Background settings → LoneStar).

- VARA + Pat profiles now keep rigctld running so Pat can read the frequency (QSY); VARA still keys the radio itself. Pat gets no rig entry when rigctld is off, which ends the "connection refused" errors.

- **Built from source.** `tools/lonestar-source-build.sh` compiles Mint's own packages (Cinnamon, Nemo, the mint tools, themes and apps) from source, signs a local repository, and the ISO build installs them from it, so the system no longer depends on Mint's prebuilt binaries for those parts. First real compile run on a 24.04 base: `cjs` and `mintinstall` needed fixes (package self-tests are skipped by default, `--run-tests` turns them on; an extra build dependency list, `tools/source-build/extra-build-deps.list`). The `backport` part of Mint's repository is now searched (xed, xreader, xviewer, pix, warpinator). `slick-greeter` is not built: Mint's version needs `lightdm-vala`, which Ubuntu 24.04 does not have, so Mint's binary is kept and branded by `lonestar-rebrand`.
- **Convert an installed Mint system (untested).** `sudo bash lonestar-convert.sh` does the Cubic build's work in place on an installed Linux Mint 22.x Cinnamon system, after a Timeshift snapshot, and `--rollback` undoes it (removes what it added, restores what it changed, leaves your home folder alone). It has only been run against a pretend system in the tests, **never on a real install**: try it in a VM first. See BUILD-GUIDE section 10i.
- **Fix:** the build-only local repository (`http://127.0.0.1:8080`) is now removed from apt's sources at the end of the build. In 1.6.7 it stayed in the image, so `sudo apt update` on an installed system tried to reach a server that was not there.

## New in 1.6.7

- **LoneStar Log** - a light logbook that is part of LoneStar (Menu > LoneStar Log, or Shack > *Logbook only*). It reads the **frequency and mode from the radio** while you log, logs **FT8/FT4 contacts from WSJT-X by itself**, uploads to **QRZ.com** and **LoTW** (through TQSL), imports/exports ADIF, and draws the contact on a **globe** with the great-circle path, distance, beam heading and the day/night line. One small Python program, one SQLite file, no internet needed to log. The Shack's FT8, JS8Call and fldigi profiles now start it instead of QLog (QLog is still installed and still in the program list).
- **Programs guide on the desktop.** A text file, *LoneStar Programs Guide*, lists every ham radio program on the system, which ones were written from scratch for LoneStar (Shack, Log, CW, setup tools), which are included from others, and which you add yourself (VARA, Winlink Express). It is put on the desktop once; delete it and it stays deleted. It lives in `/usr/share/lonestar/LoneStar-Programs.txt`.
- **LoneStar CW** - a Morse (CW) decoder and keyboard sender for people who do not know the code (Menu > LoneStar CW, or Shack > *CW*). It listens to the radio's audio and shows the Morse as text, and you type to reply. Sending works four ways: **practice** (sidetone on the speakers, nothing transmitted), **radio keyer** (recommended; the radio's own keyer sends it, started through Hamlib, so it suits many Yaesu such as the FTDX10 and FT-891, Icom and Kenwood radios), **DTR/RTS** keying from a USB serial port, or a **sound-card tone** for SSB mode. Transmit stays off until you press *Arm transmit* (it disarms after 10 minutes of no use). It has quick-text buttons (CQ, answer, report, 73), a Morse help sheet, shows each message as dots and dashes, and logs the contact to LoneStar Log with the radio's frequency. The decoder sorts dots and dashes by the sender's own timing (so uneven hand-sending copes better), follows a signal that drifts in pitch, has a Narrow/Normal/Wide filter, shows letters it is unsure of dotted, and offers *maybe* suggestions (such as TU for TV, or a callsign after DE) that you can switch off. A decoder is never perfect: clean, strong, steady signals decode well, weak or sloppy ones do not.
- **Winlink Express packet with a sound modem.** Two new Shack profiles: *Winlink Express + packet sound modem (Direwolf)* for VHF/UHF 1200/9600 baud, and *... (QtSoundModem)* for VHF 1200 / HF 300 baud. The modem starts first, then Winlink Express, with a one-time reminder of the settings: Packet TNC Type **KISS**, Model **NORMAL** (Direwolf does not support ACKMODE), Serial Port **TCP**, host **127.0.0.1**, port **8001** (Direwolf) or **8100** (QtSoundModem), TNC baud 1200 (9600 for a 9600 data jack). Set Radio Setup to *None* unless Winlink Express should tune the radio.
- Stick maker fix: unmounting a stick whose label has a space (e.g. "SANDISK USB") works.

## New in 1.6.6

- **`lonestar-make-stick.sh` - one-step persistent USB stick.** `sudo bash lonestar-make-stick.sh --iso lonestar-nix-1.6.6-amd64.iso` lists your USB sticks, installs Ventoy, copies the ISO, creates the persistence file and writes the Ventoy config. A stick that already has Ventoy is **not erased**: the new ISO replaces the old one and your persistence file (settings, VARA, logbook) is kept. It refuses internal disks and the stick the computer is running from. `--dry-run` shows what it would do without changing anything.

## New in 1.6.5

- **PACTOR modems.** Menu > PACTOR modem setup (or Shack > Set up a PACTOR modem) asks which modem you have - SCS P4dragon DR-7800 / DR-7400, PTC-IIIusb, PTC-IIusb, PTC-IIex/IIpro/II, Kantronics KAM-XL/KAM 98/KAM+/KPC-9612+, Timewave/AEA PK-232/PK-900/DSP-599zx, MFJ-1278B, or another - which port it is on, its speed, and whether the modem or a CAT cable controls the radio. The modem then appears in Winlink Express (Wine) as **COM3**, and Pat gets a PACTOR transport (experimental). Shack profiles: *Winlink over PACTOR (Winlink Express)* and *Winlink over PACTOR (Pat, experimental)*. The PACTOR protocol itself runs inside the modem; LoneStar only talks to it.
- **`lonestar-patch.sh` - update an installed system without remaking the ISO.** Unzip the new kit, then `sudo bash lonestar-patch.sh --check` (list changes), `sudo bash lonestar-patch.sh` (apply; every replaced file is backed up), `sudo bash lonestar-patch.sh --rollback` (undo). `--all` also updates udev/systemd/menu/desktop-theme files. Your settings and installed programs are never touched. It also tells you which downloaded programs (Data2G, MeshChat, ...) this system lacks.
- **Wine apps setup fixed:** portable programs such as VarAC (a folder of files, no installer) are now copied whole into the Wine drive; before, only the .exe was copied and nothing was installed. RMS Relay is now downloaded as .exe (Winlink changed it from .zip). A failed install is reported instead of ending quietly.

## New in 1.6.4

- **Radio memory and "Choose radio"** - LoneStar remembers each radio it has seen (HF rigs, FM mobiles and handhelds, TNCs). With several plugged in, pick the one to use from Shack > Choose radio. Optional "HF and FM at the same time" mode gives Direwolf/VARA FM the FM radio while HF keeps the CAT radio.
- **FM radios, 2 m / 440** - Yaesu FTM-300D (Digirig), FTM-400/500, FTM-6000, TM-V71, TM-D710, IC-2730, ID-5100, Baofeng, TYT, BTECH, AnyTone and more (list: /usr/share/lonestar/fm-radios.list). Cables: Digirig, AIOC, CM108, SignaLink; TNCs: NinoTNC, Mobilinkd, Kenwood TH-D74/D75, TM-D710. `lonestar-radio-detect --baud 9600` for 9600-baud data jacks.
- **Winlink server (e-comm)** - Pat listening for P2P (HF, FM, ARDOP, packet), LinBPQ (packet node + mailbox/BBS + RMS gateway; a gateway needs Winlink sysop approval), RMS Relay (Wine, experimental).
- **VarAC and VARA Terminal** (Wine, via Menu > Wine apps setup). One program at a time uses the VARA modem.
- **Data2G** open HF data modem and **Ragtime** chat/file transfer over it.
- **Reticulum MeshChat** - encrypted mesh messages, voice and files over Wi-Fi/LAN, internet, LoRa RNodes or packet radio. Start it from Menu > Reticulum MeshChat or the "mesh" profile in the Shack.
- **Maps** - Organic Maps is the everyday maps app (download your region once, use it offline); GNOME Maps for online use; QMapShack is now "Garmin GPS tools".
- **CHIRP** for programming FM radios.
- Fixes: `lonestar-ax25 tnc` no longer exits silently when only KISS_PORT is set; Data2G finds USB sound cards by name.

## New in 1.6.3
- **Installer crash fixed** ("Installer crashed" at *Almost finished copying files*). The kit used to remove Mint's installer slideshow package. Without a slideshow, Mint's installer drops its admin rights and never takes them back, so its final step quits with "Refusing to initialize GTK+". The slideshow package now stays installed and shows LoneStar slides. Rebuilding in an old Cubic project reinstalls it.

## New in 1.6.2
- The live login screen from 1.6.1 is gone. The live USB logs straight in again, like stock Mint.
- **ARDOP** (ardopcf): open-source HF modem for Winlink with Pat. New Shack profile *Winlink over HF with ARDOP*.
- **QtSoundModem** (UZ7HO-style sound modem: FM 1200 / HF 300 baud packet) and **QtTermTCP** packet terminal. New Shack profiles *FM packet* and *HF packet*.
- Dual boot: the installed boot menu always lists Windows and other Linux systems (shown for 10 s) and names the LoneStar entry **LoneStar \*Nix**. BUILD-GUIDE 6.2 has the Mint / Windows dual-boot steps.

## New in 1.6.1
- Conky: callsign and grid on their own line under "LoneStar *Nix" once Station Setup has run (no more "run setup").

## New in 1.6 - plug and play
- Radio found automatically every time the Shack starts (model, CAT port, baud, sound card, PTT). Asks the model once only if the cable doesn't say.
- Wine COM ports fixed: COM1 = radio CAT, COM2 = PTT, set via Wine's registry; rigctld kept off while VARA/Winlink Express run; the Shack names any program holding the port.
- Conky panel is a movable window that remembers its position (or pin it to the desktop).
- **LoneStar Shack** and **Stop LoneStar Shack** icons on the desktop.
- VOACAP fixed: installed from Ubuntu's packages (source build as fallback), sets up `~/itshfbc` itself, shows errors, offers install if missing.
- Live USB logs in as **lonestar@lonestar**: `lonestar-cubic-boot.sh` (run on the host) fixes Mint's boot lines and renames the boot menu.
- Live USB boots reliably: the build keeps Mint's own kernel for the ISO (a kernel pulled in by updates left it unbootable); installed systems still get kernel updates.
- Installed systems drop the install-USB `cdrom:` entry from apt sources at boot, so Mint/Ubuntu updates work normally.

- **Wallpapers** - sixteen original LoneStar backgrounds (Texas dusk, lone star night, HF waterfall, Morse lines, tower at sunset, Yagi on the hill, great-circle paths, bluebonnets, oscilloscope, topo map, aurora, moon and dipole, Smith chart, EmComm beacon, a light paper-and-star one, prairie night) are in *Backgrounds* under the LoneStar folder. They are made by `art/make-wallpapers.py`.

- **No more "Linux Mint" on screen** - `sudo lonestar-rebrand` (it also runs during the build and with `lonestar-patch.sh --all`) sets the OS name in System Info, About, neofetch, `lsb_release`, the login text and the boot menu, renames menu and autostart entries that say "Linux Mint", and removes Mint web links from the OS description. `sudo lonestar-rebrand --check` lists anything left. It deliberately keeps `ID=linuxmint`, the `mint-*` packages and the Mint apt repository, because Update Manager and package updates depend on them.

- **Licenses** - `LICENSE` (MIT, for the original LoneStar *Nix work), `THIRD-PARTY-NOTICES.md` (every program the kit adds, with its license and source; items marked VERIFY need checking before you share an ISO) and `SOURCE-OFFER.txt` (fill in the contact line before you give out an ISO). On the installed system they are in `/usr/share/doc/lonestar-nix/`.


- **Releasing a new version** - run `tools/bump-version.sh X.Y.Z`. It sets the version in `lonestar.conf` and in every marked line of the BUILD-GUIDE, so the guide always matches the kit. Then add a "## New in X.Y.Z" section at the top of this README. The tests fail if the guide or the README fall behind.

- **Build from Mint's source** - `tools/lonestar-source-build.sh all` fetches Mint's source packages, rebrands them in the source, compiles them in a clean Ubuntu 24.04 chroot and publishes your own signed apt repository; `LOCAL_REPO_URL=... bash lonestar-setup.sh` then builds the ISO from it. Logic and repack are tested; the full compile is not yet proven. See BUILD-GUIDE section 10h.

