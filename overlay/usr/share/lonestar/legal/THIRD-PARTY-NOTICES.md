# Third-party software in LoneStar *Nix

LoneStar *Nix is built on Linux Mint 22.3 (Cinnamon), which is built on Ubuntu 24.04.
Almost everything on the system is someone else's software, under its own license.
Every program installed from the Mint or Ubuntu repositories carries its license text
in `/usr/share/doc/<package>/copyright`.

"Linux Mint", "Ubuntu", "Firefox" and the other names below belong to their owners.
LoneStar *Nix is not made, endorsed or supported by them.

**Status column:** *known* means I am confident of the license; **VERIFY** means check
the program's own repository before you distribute a build that contains it.

## The base system

| Part | License | Status | Source |
|---|---|---|---|
| Linux kernel | GPL-2.0 | known | https://www.kernel.org, `apt source linux` |
| Ubuntu 24.04 packages | each its own (mostly GPL, LGPL, MIT, BSD) | known | `apt source <pkg>`, https://launchpad.net/ubuntu |
| Linux Mint packages, Cinnamon, Mint tools | GPL (versions vary by package) | known | https://github.com/linuxmint |
| Firefox | MPL-2.0 (the name and logo are Mozilla trademarks) | known | https://www.mozilla.org |
| LibreOffice | MPL-2.0 | known | https://www.libreoffice.org |
| Wine | LGPL-2.1-or-later | known | https://www.winehq.org |

## Ham radio programs from the Ubuntu and Mint repositories

Hamlib (LGPL-2.1 libraries, GPL tools), fldigi, flrig, flmsg, flamp (GPL-3.0),
WSJT-X and JS8Call (GPL-3.0), Direwolf (GPL-2.0-or-later), Pat (MIT), Xastir (GPL-2.0),
GQRX (GPL-3.0), Gpredict (GPL-2.0), QLog, CQRLOG, KLog, TLF (GPL).
Status: known, but each package's own copyright file is the authority.

## Programs the kit downloads while building

| Program | License | Status | Source |
|---|---|---|---|
| Mercury HF modem (Rhizomatica) | check its repository | **VERIFY** | https://github.com/Rhizomatica/mercury |
| ardopcf (ARDOP) | check its repository | **VERIFY** | https://github.com/pflarue/ardop |
| Ragtime | check its repository | **VERIFY** | https://github.com/baitisj/ragtime |
| Data2G (installed under /opt/data2g) | check where you got it | **VERIFY** | |
| LinBPQ, QtSoundModem, QtTermTCP (G8BPQ) | GPL (check each) | **VERIFY** | https://github.com/g8bpq |
| SDR++ | GPL-3.0 | known | https://github.com/AlexandreRouma/SDRPlusPlus |
| CHIRP | GPL-3.0 | known | https://github.com/kk7ds/chirp |
| YAAC (KA2DDO) | free for use; redistribution terms unknown | **VERIFY** | https://www.ka2ddo.org/ka2ddo/YAAC.zip |
| Organic Maps (Flatpak) | Apache-2.0 | known | https://github.com/organicmaps/organicmaps |

If a program's license does not allow you to include it in an ISO you share, take it
out of the build and let the user download it on their own computer instead.

## Not included, on purpose

VARA HF, VARA FM, VARA terminals, Winlink Express, RMS Relay and VarAC are separately
licensed programs. They are not in the kit or the ISO. Each person installs their own
copy under the author's terms.

## Original LoneStar *Nix work

The kit, LoneStar Shack, LoneStar CW, LoneStar Log, lonestar-rebrand, the helper
tools and the wallpapers are under the MIT license (see LICENSE).

The wallpaper `lonestar-cross-eagle-flag.jpg` (cross, eagle and flag at sunrise) was made by
the LoneStar *Nix author with an AI image generator (ChatGPT). To the extent anyone holds any rights in
it, the author offers it under the same MIT license as the other wallpapers (see LICENSE). In
some countries, including the United States, a picture made entirely by AI may not be
protected by copyright at all, so no one may be able to license it. The terms of the generator
that made it also apply. This is a statement of what the author intends, not legal advice.

## What stays "Linux Mint" on purpose

`ID=linuxmint` in /etc/os-release, the `mint-*` and `linuxmint-*` package names and the
Mint apt repository are kept so that updates keep working. They are accurate statements
of where the software comes from, not branding.
