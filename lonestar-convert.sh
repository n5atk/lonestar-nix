#!/usr/bin/env bash
# lonestar-convert.sh - turn an INSTALLED Linux Mint 22.x Cinnamon system into LoneStar *Nix,
# and undo it again if you want.
#
# *** UNTESTED on a real system. The tests run it only against a pretend system (stand-in package
# *** tools, fake folders). Try it in a VM first and keep a Timeshift snapshot you can restore.
#
#   sudo bash lonestar-convert.sh --check       look only: what would happen, is this system suitable
#   sudo bash lonestar-convert.sh               convert (asks first)
#   sudo bash lonestar-convert.sh --status      what was converted, when, and where the undo data is
#   sudo bash lonestar-convert.sh --rollback    undo the last conversion (asks first; --dry-run to look)
#
# Options: --yes (do not ask)  --no-snapshot (no Timeshift snapshot)  --force (skip the safety checks)
#          --dry-run (with --rollback: list what would be undone)   --id STAMP (roll back an older one)
#          module names (e.g. 60-overlay 70-branding) run only those modules
#
# What it does: takes a Timeshift snapshot (if Timeshift is set up), writes down what the system
# looks like (packages, files, services), then runs the same modules as the ISO build with
# lonestar.conf deciding what is installed: the ham radio programs, the LoneStar tools, menus,
# radio-cable rules and the LoneStar name and pictures. It does NOT run a system upgrade and does NOT
# remove packages you installed yourself; your files and settings in your home folder are not touched.
#
# Rollback removes the packages the conversion added, puts back the files and services it
# changed (only those you have not changed since) and restores the Mint pictures and names. It does
# not downgrade packages that were updated, and it leaves your home folder alone. Timeshift is the
# way back for anything this cannot reverse. A copy of this script and the undo data stay in
# /var/backups/lonestar-convert, so rollback works even if you delete the kit.
# LSC_ROOT / LSC_STATE are used by the tests.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${LSC_ROOT:-}"
STATE="${LSC_STATE:-$ROOT/var/backups/lonestar-convert}"
PY="$HERE/tools/convert_undo.py"; [[ -f "$PY" ]] || PY="$HERE/convert_undo.py"
KIT_DIR="$HERE"

mode=convert; YES=0; NOSNAP=0; FORCE=0; DRY=0; ID=""; MODS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --check|-n) mode=check ;;
    --status) mode=status ;;
    --rollback) mode=rollback ;;
    --yes|-y) YES=1 ;;
    --no-snapshot) NOSNAP=1 ;;
    --force) FORCE=1 ;;
    --dry-run) DRY=1 ;;
    --id) ID="${2:?--id needs a stamp}"; shift ;;
    -h|--help) sed -n 2,26p "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "unknown option: $1 (try --help)"; exit 2 ;;
    *) MODS+=("${1%.sh}") ;;
  esac
  shift
done

c_info=$'\e[1;34m'; c_ok=$'\e[1;32m'; c_warn=$'\e[1;33m'; c_err=$'\e[1;31m'; c_off=$'\e[0m'
say()  { echo "${c_info}[*]${c_off} $*"; }
good() { echo "${c_ok}[+]${c_off} $*"; }
warn() { echo "${c_warn}[!]${c_off} $*"; }
stop() { echo "${c_err}[x]${c_off} $*"; exit 1; }
ask()  { ((YES)) && return 0; local a; printf '%s [y/N] ' "$1" >&2; read -r a </dev/tty 2>/dev/null || a=n; printf '\n' >&2; [[ "$a" =~ ^[Yy] ]]; }

[[ $EUID -eq 0 || -n "$ROOT" ]] || stop "Run with sudo:  sudo bash $(basename "$0") ${*:-}"
[[ -f "$PY" ]] || stop "convert_undo.py not found next to this script ($PY)"

OSR="$ROOT/etc/os-release"
osval() { sed -nE "s/^$1=\"?([^\"]*)\"?\$/\1/p" "$ROOT/usr/lib/os-release" "$OSR" 2>/dev/null | head -1; }
installed_names() { dpkg-query -W -f='${Package}:${Architecture}\t${db:Status-Abbrev}\n' 2>/dev/null | awk '$2 ~ /^ii/ {print $1}' | sort -u; }
names_of() { cut -f1 "$1" | sort -u; }
latest_stamp() { ls -1 "$STATE" 2>/dev/null | grep -E '^[0-9]{8}-[0-9]{6}$' | sort | tail -1; }
st_get() { sed -nE "s/^$2=(.*)$/\1/p" "$1/state" 2>/dev/null | head -1; }
st_set() { local f="$1/state" k="$2" v="$3"; touch "$f"; if grep -q "^$k=" "$f"; then sed -i "s|^$k=.*|$k=$v|" "$f"; else echo "$k=$v" >> "$f"; fi; }

UNITS="ModemManager.service direwolf.service rigctld.service gpsd.service gpsd.socket lonestar-apt-clean.service"
APT_Q=(-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
aptq() { DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get "${APT_Q[@]}" "$@" </dev/null; }

# ---------------------------------------------------------------- checks
preflight() {
  local id ver; id="$(osval ID)"; ver="$(osval VERSION_ID)"
  [[ "$id" == linuxmint ]] || stop "This is not Linux Mint (ID=${id:-unknown}). The converter is for an installed Linux Mint 22.x Cinnamon."
  if [[ "$ver" != 22* ]]; then
    ((FORCE)) && warn "Linux Mint ${ver:-?}: this kit is made for 22.x (Ubuntu 24.04) - going on because of --force" \
      || stop "Linux Mint ${ver:-unknown} found. This kit is for 22.x (Ubuntu 24.04); Mint 27 needs a newer kit. (--force goes on anyway.)"
  fi
  if grep -qE 'boot=casper|boot=live' "$ROOT/proc/cmdline" 2>/dev/null; then
    stop "This is a live USB session. The converter is for an installed system; for an ISO use the Cubic steps in BUILD-GUIDE.md."
  fi
  [[ -x "$ROOT/usr/bin/cinnamon" ]] || warn "Cinnamon is not installed; the LoneStar menus and look are made for Cinnamon."
  local cur; cur="$(latest_stamp)"
  if [[ -n "$cur" && "$(st_get "$STATE/$cur" status)" == converted ]]; then
    ((FORCE)) || stop "This system was already converted ($cur). Undo it first with --rollback, or update with lonestar-patch.sh --all. (--force converts again.)"
  elif [[ -n "$(osval LONESTAR_VERSION)" || -d "$ROOT/usr/share/lonestar/branding" ]]; then
    stop "This is already LoneStar *Nix ($(osval LONESTAR_VERSION)). To bring it up to date use:  sudo bash lonestar-patch.sh --all"
  fi
  local free_kb; free_kb="$(df -Pk "${ROOT:-/}" 2>/dev/null | awk 'NR==2 {print $4}')"
  local need_gb="${LSC_MINFREE_GB:-12}"
  if [[ -n "$free_kb" && "$free_kb" -lt $((need_gb*1024*1024)) ]]; then
    ((FORCE)) && warn "Less than 12 GB free" || stop "Only $((free_kb/1024/1024)) GB free on /. The full conversion needs about 12 GB (my estimate: Wine, SDR and logging programs are big). Free some space, or use --force."
  fi
  if [[ ! -f "$KIT_DIR/lonestar.conf" || ! -d "$KIT_DIR/modules" || ! -d "$KIT_DIR/overlay" ]]; then
    stop "Run this from the unzipped kit folder (lonestar.conf, modules/ and overlay/ must be next to it)."
  fi
}

show_plan() {
  # shellcheck disable=SC1091
  source "$KIT_DIR/lonestar.conf"
  echo
  warn "UNTESTED: this converter has not been run on a real installed system yet. Use a VM, or be sure you can restore the Timeshift snapshot."
  echo
  echo "  Converting this system to $DISTRO_NAME $DISTRO_VERSION will:"
  echo "    - take a Timeshift snapshot first (if Timeshift is set up)"
  echo "    - install the programs chosen in lonestar.conf (ham radio, logging, Winlink, SDR, Wine for VARA ...)"
  echo "    - add the LoneStar tools, menus, radio-cable rules and Station Setup (shown at your next login)"
  echo "    - change the name and pictures from Linux Mint to LoneStar *Nix (updates from Mint keep working)"
  echo "    - NOT upgrade the system, NOT remove your own packages, NOT touch your home folder"
  echo "    - take roughly 10-40 minutes and several GB of downloads"
  echo "  Undo it later with:  sudo bash /var/backups/lonestar-convert/tools/lonestar-convert.sh --rollback"
  echo
}

# ---------------------------------------------------------------- convert
do_convert() {
  preflight
  show_plan
  [[ "$mode" == check ]] && { good "Check only: this system is suitable. Nothing was changed."; return 0; }
  ask "Convert this system now?" || stop "Cancelled. Nothing was changed."

  local snap="none"
  if ((NOSNAP)); then
    warn "No snapshot (--no-snapshot). The only way back is this script's --rollback."
  elif command -v timeshift >/dev/null 2>&1; then
    say "Taking a Timeshift snapshot (a few minutes)"
    if timeshift --create --comments "Before LoneStar conversion" --tags O --scripted; then
      snap="timeshift"; good "Snapshot taken (open Timeshift to see it)"
    else
      warn "Timeshift could not take a snapshot (is it set up? open Timeshift once and choose a backup location)."
      ((YES)) && stop "Stopping: no snapshot. Run again with --no-snapshot if you accept that." \
        || ask "Continue WITHOUT a snapshot?" || stop "Cancelled. Nothing was changed."
    fi
  else
    warn "Timeshift is not installed (sudo apt install timeshift) - no snapshot."
    ask "Continue WITHOUT a snapshot?" || stop "Cancelled. Nothing was changed."
  fi

  local stamp; stamp="$(date +%Y%m%d-%H%M%S)"; local U="$STATE/$stamp"
  mkdir -p "$U" "$STATE/tools"
  install -m 755 "$HERE/lonestar-convert.sh" "$STATE/tools/lonestar-convert.sh" 2>/dev/null || cp -f "$0" "$STATE/tools/lonestar-convert.sh"
  install -m 644 "$PY" "$STATE/tools/convert_undo.py"
  st_set "$U" status started; st_set "$U" snapshot "$snap"; st_set "$U" started "$(date -Is)"
  # shellcheck disable=SC1091
  source "$KIT_DIR/lonestar.conf"; st_set "$U" version "$DISTRO_VERSION"

  say "Writing down what the system looks like now (for the undo)"
  record_state "$U" before
  python3 -I "$PY" manifest --out "$U/before.manifest.json" || stop "Could not list the files."
  python3 -I "$PY" backup --manifest "$U/before.manifest.json" --out "$U/files.tar.gz" || stop "Could not keep a copy of the files."
  ( cd "$KIT_DIR/overlay" && find . -type f -o -type l | sed 's|^\.||' | sort ) > "$U/overlay.list"

  # Run the same modules as the ISO build, in "installed system" mode
  export LONESTAR_CONVERT=1 KIT_DIR
  export LOG_DIR="${LOG_DIR:-$ROOT/var/log/lonestar-build}"
  # shellcheck disable=SC1091
  source "$KIT_DIR/lonestar.conf"
  UPGRADE_SYSTEM=no; RENAME_LIVE_USER=no       # no system upgrade, no live-USB user rename
  # shellcheck disable=SC1091
  source "$KIT_DIR/lib/common.sh"
  : > "$REPORT"
  local mods=("$KIT_DIR"/modules/*.sh) m
  if [[ ${#MODS[@]} -gt 0 ]]; then mods=(); for m in "${MODS[@]}"; do mods+=("$KIT_DIR/modules/$m.sh"); done; fi
  for m in "${mods[@]}"; do
    [[ -f "$m" ]] || { warn "No such module: $m"; continue; }
    echo; say "===== $(basename "$m") ====="
    ( source "$m" ) || warn "Module $(basename "$m"): its last step returned an error (see $LOG_DIR)"
  done
  rm -f "$ROOT/etc/apt/apt.conf.d/99lonestar-build"
  update-grub >/dev/null 2>&1 || true

  record_state "$U" after
  python3 -I "$PY" manifest --out "$U/after.manifest.json" || warn "Could not list the files after the conversion; rollback will be limited."
  st_set "$U" status converted; st_set "$U" finished "$(date -Is)"
  echo
  say "Build report ($REPORT):"
  grep -E '^(WARN|FAIL)' "$REPORT" || good "No warnings."
  echo
  good "Converted to $DISTRO_NAME $DISTRO_VERSION. Log out and back in (or reboot) to see everything."
  echo "    Station Setup opens at your next login. To undo:"
  echo "      sudo bash $STATE/tools/lonestar-convert.sh --rollback"
}

# what the packages, diversions, services and flatpaks look like (before / after)
record_state() {
  local U="$1" w="$2" u
  dpkg-query -W -f='${Package}:${Architecture}\t${Version}\t${db:Status-Abbrev}\n' 2>/dev/null | awk -F'\t' '$3 ~ /^ii/ {print $1"\t"$2}' | sort > "$U/packages.$w"
  apt-mark showmanual 2>/dev/null | sort > "$U/manual.$w"
  dpkg --print-foreign-architectures 2>/dev/null | sort > "$U/arch.$w"
  dpkg-divert --list 2>/dev/null | sort > "$U/diversions.$w"
  : > "$U/units.$w"
  for u in $UNITS; do printf '%s\t%s\n' "$u" "$(systemctl is-enabled "$u" 2>/dev/null || true)" >> "$U/units.$w"; done
  if command -v flatpak >/dev/null 2>&1; then flatpak list --system --app --columns=application 2>/dev/null | sort > "$U/flatpak.$w"; else : > "$U/flatpak.$w"; fi
}

# ---------------------------------------------------------------- status
do_status() {
  local s; s="${ID:-$(latest_stamp)}"
  [[ -n "$s" ]] || { echo "No conversion has been made on this system."; return 0; }
  local U="$STATE/$s"
  echo "Conversion $s"
  echo "  status:    $(st_get "$U" status)"
  echo "  version:   $(st_get "$U" version)"
  echo "  snapshot:  $(st_get "$U" snapshot)"
  echo "  started:   $(st_get "$U" started)"
  echo "  finished:  $(st_get "$U" finished)"
  [[ -f "$U/packages.before" && -f "$U/packages.after" ]] && echo "  packages added: $(comm -13 <(names_of "$U/packages.before") <(names_of "$U/packages.after") | wc -l)"
  echo "  undo data: $U"
}

# ---------------------------------------------------------------- rollback
do_rollback() {
  local s; s="${ID:-$(latest_stamp)}"
  [[ -n "$s" && -d "$STATE/$s" ]] || stop "No conversion found to undo (looked in $STATE)."
  local U="$STATE/$s"
  [[ "$(st_get "$U" status)" == converted || "$(st_get "$U" status)" == started ]] || stop "Conversion $s is already $(st_get "$U" status). Nothing to undo."
  [[ -f "$U/before.manifest.json" && -f "$U/packages.before" ]] || stop "The undo data for $s is incomplete ($U)."
  [[ -f "$U/after.manifest.json" ]] || { warn "The conversion did not finish (no 'after' record); only the packages and diversions can be undone."; }

  local added=() gone=() n x
  local have_after=1; [[ -f "$U/packages.after" ]] || have_after=0
  if ((have_after)); then
    mapfile -t cand < <(comm -13 <(names_of "$U/packages.before") <(names_of "$U/packages.after"))
  else
    mapfile -t cand < <(comm -13 <(names_of "$U/packages.before") <(installed_names))
  fi
  local now; now="$(installed_names)"
  for n in "${cand[@]}"; do grep -qxF "$n" <<<"$now" && added+=("$n"); done
  mapfile -t cand < <(comm -23 <(names_of "$U/packages.before") <(echo "$now"))
  gone=("${cand[@]}")
  local divs=(); [[ -f "$U/diversions.after" ]] && mapfile -t divs < <(comm -13 "$U/diversions.before" "$U/diversions.after")

  echo
  echo "  Undoing conversion $s ($(st_get "$U" version)):"
  echo "    - ${#added[@]} packages to remove"
  echo "    - ${#gone[@]} packages that were removed to put back"
  echo "    - ${#divs[@]} replaced Mint pictures/files to restore"
  echo "    - changed files put back, added files removed (only ones you have not changed since)"
  echo "    - your home folder is not touched; packages that were updated are not downgraded"
  echo
  if ((DRY)); then
    say "Files:"; python3 -I "$PY" restore --undo "$U" --dry-run
    ((${#added[@]})) && { say "Packages that would be removed:"; printf '    %s\n' "${added[@]}"; }
    good "Dry run: nothing was changed."; return 0
  fi
  ask "Undo the conversion now?" || stop "Cancelled. Nothing was changed."

  # 1. replaced files come back first (the original names are free again)
  local line target
  for line in "${divs[@]}"; do
    [[ "$line" =~ ^local\ diversion\ of\ (.+)\ to\ (.+)$ ]] || continue
    target="${BASH_REMATCH[1]}"
    rm -f "$ROOT$target"
    dpkg-divert --quiet --local --rename --remove "$target" 2>/dev/null || warn "Could not restore $target"
  done
  update-alternatives --remove default.plymouth /usr/share/plymouth/themes/lonestar/lonestar.plymouth >/dev/null 2>&1 || true

  # 2. packages the conversion added (never anything that was installed before)
  if ((${#added[@]})); then
    local sim danger=()
    sim="$(apt-get -s purge "${added[@]}" 2>/dev/null | awk '/^Purg/ {print $2}' | sed 's/:.*//')"
    for x in $sim; do
      grep -qxF "$x" <(printf '%s\n' "${added[@]}" | sed 's/:.*//') && continue
      grep -qE "^$x(:|\$)" <(names_of "$U/packages.before") && danger+=("$x")
    done
    if ((${#danger[@]})) && ! ((FORCE)); then
      warn "Not removing the added packages: it would also remove programs you had before: ${danger[*]}"
      warn "Remove them yourself in Software Manager, or restore the Timeshift snapshot."
    else
      say "Removing ${#added[@]} packages"
      aptq purge "${added[@]}" || warn "Some packages could not be removed (see the messages above)"
    fi
  fi
  if ((${#gone[@]})); then
    say "Putting back ${#gone[@]} packages that were removed"
    aptq install "${gone[@]}" || { for x in "${gone[@]}"; do aptq install "$x" >/dev/null 2>&1 || warn "$x could not be reinstalled"; done; }
  fi
  if [[ -f "$U/arch.before" ]] && ! grep -qx i386 "$U/arch.before" && dpkg --print-foreign-architectures 2>/dev/null | grep -qx i386; then
    dpkg --remove-architecture i386 2>/dev/null || warn "i386 support stays on (some 32-bit packages remain)"
  fi

  # 3. files
  say "Putting back files"
  python3 -I "$PY" restore --undo "$U"

  # 4. services
  local unit was cur
  while IFS=$'\t' read -r unit was; do
    [[ -n "$unit" ]] || continue
    cur="$(systemctl is-enabled "$unit" 2>/dev/null || true)"
    [[ "$cur" == "$was" ]] && continue
    [[ "$cur" == masked ]] && systemctl unmask "$unit" >/dev/null 2>&1
    case "$was" in
      masked) systemctl mask "$unit" >/dev/null 2>&1 ;;
      enabled) systemctl enable "$unit" >/dev/null 2>&1 ;;
      disabled) systemctl disable "$unit" >/dev/null 2>&1 ;;
    esac
  done < "$U/units.before"

  # 5. Flatpak apps the conversion added
  if command -v flatpak >/dev/null 2>&1 && [[ -f "$U/flatpak.after" ]]; then
    for x in $(comm -13 "$U/flatpak.before" "$U/flatpak.after"); do flatpak uninstall --system --noninteractive -y "$x" >/dev/null 2>&1 || true; done
  fi

  # 6. rebuild what depends on the files
  say "Refreshing menus, desktop defaults, boot files"
  glib-compile-schemas "$ROOT/usr/share/glib-2.0/schemas" >/dev/null 2>&1 || true
  update-desktop-database -q "$ROOT/usr/share/applications" >/dev/null 2>&1 || true
  systemctl daemon-reload >/dev/null 2>&1 || true
  for x in "$ROOT"/usr/share/icons/*/; do gtk-update-icon-cache -qf "$x" >/dev/null 2>&1 || true; done
  update-initramfs -u -k all >/dev/null 2>&1 || warn "Could not rebuild the boot files (run: sudo update-initramfs -u -k all)"
  update-grub >/dev/null 2>&1 || true
  apt-get update >/dev/null 2>&1 || true

  st_set "$U" status rolled-back; st_set "$U" rolled_back "$(date -Is)"
  echo
  good "Undone. Reboot to finish. Your home folder was not touched."
  echo "    If anything still looks wrong, restore the Timeshift snapshot named 'Before LoneStar conversion'."
}

case "$mode" in
  convert|check) do_convert ;;
  status) do_status ;;
  rollback) do_rollback ;;
esac
