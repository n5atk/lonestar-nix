#!/usr/bin/env bash
# lonestar-make-stick.sh - make (or update) a persistent LoneStar *Nix USB stick with Ventoy.
#
#   sudo bash lonestar-make-stick.sh                      # asks for everything
#   sudo bash lonestar-make-stick.sh --iso lonestar-nix-1.6.6-amd64.iso
#   sudo bash lonestar-make-stick.sh --iso X.iso --device /dev/sdb --size 16384
#   sudo bash lonestar-make-stick.sh --iso X.iso --dry-run   # show what it would do, change nothing
#
# New stick (no Ventoy yet): installs Ventoy (ERASES the stick), copies the ISO, creates the
#   persistence file, writes ventoy/ventoy.json.
# Stick that already has Ventoy: NOTHING is erased. The new ISO is copied over, the old LoneStar
#   ISO is replaced, and persistence.dat (your settings, VARA, logbook) is kept.
# Options: --iso FILE  --device /dev/sdX  --size MB (persistence, default 16384)
#          --ventoy DIR (an extracted Ventoy; default: downloaded from github.com/ventoy/Ventoy)
#          --dry-run    --help
set -uo pipefail

ISO="" DEV="" SIZE=16384 VENTOY_DIR="" DRY=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --iso) ISO="$2"; shift 2 ;;       --device) DEV="$2"; shift 2 ;;
    --size) SIZE="$2"; shift 2 ;;     --ventoy) VENTOY_DIR="$2"; shift 2 ;;
    --dry-run|-n) DRY=1; shift ;;
    -h|--help) sed -n 2,16p "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1 (try --help)"; exit 2 ;;
  esac
done
die() { echo "ERROR: $*" >&2; exit 1; }
say() { echo "• $*"; }
run() { if [[ -n "$DRY" ]]; then echo "  [dry-run] $*"; else "$@"; fi; }
[[ $EUID -eq 0 || -n "$DRY" ]] || die "Run with sudo:  sudo bash $0 $*"
[[ "$SIZE" =~ ^[0-9]+$ && "$SIZE" -ge 512 ]] || die "--size must be a number of MB, at least 512"

# ---- the ISO -------------------------------------------------------------------------------
if [[ -z "$ISO" ]]; then
  mapfile -t found < <(ls -1t ./*.iso "$HOME"/Downloads/*.iso "${SUDO_USER:+/home/$SUDO_USER/Downloads}"/*.iso 2>/dev/null | grep -i 'lonestar' | head -5)
  if [[ ${#found[@]} -eq 1 ]]; then ISO="${found[0]}"; say "Using $ISO"
  else
    [[ ${#found[@]} -gt 0 ]] && { echo "ISO files found:"; printf '  %s\n' "${found[@]}"; }
    read -rp "Path to the LoneStar ISO: " ISO
  fi
fi
[[ -f "$ISO" ]] || die "ISO not found: $ISO"
[[ "${ISO,,}" == *.iso ]] || die "That is not an .iso file: $ISO"
ISO_NAME="$(basename "$ISO")"; ISO_NAME="${ISO_NAME// /_}"        # Ventoy persistence wants no spaces

# ---- which stick ---------------------------------------------------------------------------
LSBLK_JSON() { if [[ -n "${LONESTAR_LSBLK:-}" ]]; then cat "$LONESTAR_LSBLK"; else lsblk -J -b -o NAME,PATH,SIZE,MODEL,TRAN,RM,HOTPLUG,TYPE,MOUNTPOINTS,LABEL 2>/dev/null; fi; }
list_sticks() {   # prints: path|size_gb|model|system(yes/no)   for every USB / removable whole disk
  LSBLK_JSON | python3 -I -c '
import json, sys
SYS = {"/", "/boot", "/boot/efi", "/home", "/usr", "/var", "/etc"}
def mounts(n):
    out = [m for m in (n.get("mountpoints") or []) if m]
    for c in n.get("children") or []: out += mounts(c)
    return out
for d in json.load(sys.stdin).get("blockdevices", []):
    if d.get("type") != "disk": continue
    removable = str(d.get("rm")).lower() in ("1", "true") or str(d.get("hotplug")).lower() in ("1", "true") or d.get("tran") == "usb"
    if not removable: continue
    system = "yes" if SYS & set(mounts(d)) else "no"
    print("%s|%.1f|%s|%s" % (d.get("path") or "/dev/" + d["name"], int(d.get("size") or 0) / 1e9, (d.get("model") or "USB disk").strip(), system))
'
}
sticks="$(list_sticks)"
[[ -n "$sticks" ]] || die "No USB stick found. Plug it in and run this again."
if [[ -z "$DEV" ]]; then
  echo; echo "USB sticks found:"; i=0; paths=()
  while IFS='|' read -r p g m s; do i=$((i+1)); paths+=("$p"); printf '  %d) %s  %s GB  %s%s\n' "$i" "$p" "$g" "$m" "$([[ $s == yes ]] && echo '  <-- IN USE BY THIS COMPUTER')"; done <<<"$sticks"
  read -rp "Which one is the stick? (number): " n
  [[ "$n" =~ ^[0-9]+$ && "$n" -ge 1 && "$n" -le ${#paths[@]} ]] || die "Not a valid choice"
  DEV="${paths[$((n-1))]}"
fi
row="$(awk -F'|' -v d="$DEV" '$1==d' <<<"$sticks")"
[[ -n "$row" ]] || die "$DEV is not a USB / removable disk. Refusing to touch it."
[[ "$(cut -d'|' -f4 <<<"$row")" == no ]] || die "$DEV holds the running system. Refusing."
GB="$(cut -d'|' -f2 <<<"$row")"; MODEL="$(cut -d'|' -f3 <<<"$row")"
need_gb=$(( (SIZE + 4096) / 1024 + 1 ))
python3 -I -c "import sys; sys.exit(0 if float('$GB') >= $need_gb else 1)" || die "The stick is $GB GB; this needs about $need_gb GB (ISO + $SIZE MB persistence). Use --size to make persistence smaller."

part1() { [[ "$DEV" =~ [0-9]$ ]] && echo "${DEV}p1" || echo "${DEV}1"; }
has_ventoy() { LSBLK_JSON | python3 -I -c '
import json, sys
dev = sys.argv[1]
for d in json.load(sys.stdin).get("blockdevices", []):
    if (d.get("path") or "/dev/" + d["name"]) == dev:
        labels = [c.get("label") for c in d.get("children") or []]
        sys.exit(0 if "Ventoy" in labels and "VTOYEFI" in labels else 1)
sys.exit(1)' "$DEV"; }

echo
if has_ventoy; then MODE=update; say "$DEV ($MODEL, $GB GB) already has Ventoy: nothing will be erased."
else MODE=new; say "$DEV ($MODEL, $GB GB) will be ERASED and set up with Ventoy."; fi
if [[ -z "$DRY" ]]; then
  if [[ $MODE == new ]]; then
    read -rp "Type the device name ($DEV) to confirm erasing it: " c; [[ "$c" == "$DEV" ]] || die "Not confirmed - nothing was changed."
  else read -rp "Continue? [y/N] " c; [[ "${c,,}" == y* ]] || die "Cancelled."; fi
fi

# ---- Ventoy --------------------------------------------------------------------------------
get_ventoy() {
  [[ -n "$DRY" && -z "$VENTOY_DIR" ]] && { VENTOY_DIR="<Ventoy, downloaded>"; return; }
  [[ -n "$VENTOY_DIR" ]] && { [[ -x "$VENTOY_DIR/Ventoy2Disk.sh" || -f "$VENTOY_DIR/Ventoy2Disk.sh" ]] || die "No Ventoy2Disk.sh in $VENTOY_DIR"; return; }
  say "Downloading Ventoy..."
  local tmp url; tmp="$(mktemp -d)"
  url="$(curl -fsSL https://api.github.com/repos/ventoy/Ventoy/releases/latest | grep -oE 'https://[^"]+ventoy-[0-9.]+-linux\.tar\.gz' | head -1)"
  [[ -n "$url" ]] || die "Could not find Ventoy online. Download it from ventoy.net, extract it, and use --ventoy <folder>."
  run curl -fL --retry 3 -o "$tmp/ventoy.tgz" "$url" || die "Ventoy download failed"
  run tar xzf "$tmp/ventoy.tgz" -C "$tmp" && VENTOY_DIR="$(ls -d "$tmp"/ventoy-*/ 2>/dev/null | head -1)"
  VENTOY_DIR="${VENTOY_DIR:-$tmp/ventoy-DRYRUN}"
}
[[ $MODE == new || -z "$DRY" ]] && get_ventoy
[[ -n "$VENTOY_DIR" ]] || VENTOY_DIR="(Ventoy folder)"

# Unmount every partition on the stick, by DEVICE (mount folders can contain spaces, like "SANDISK USB").
stick_parts() { LSBLK_JSON | python3 -I -c '
import json, sys
dev = sys.argv[1]
for d in json.load(sys.stdin).get("blockdevices", []):
    if (d.get("path") or "/dev/" + d["name"]) == dev:
        for c in d.get("children") or []: print(c.get("path") or "/dev/" + c["name"])
' "$DEV"; }
while IFS= read -r part; do
  [[ -n "$part" ]] || continue
  run umount "$part" 2>/dev/null
  if [[ -z "$DRY" ]] && findmnt -rn -S "$part" >/dev/null 2>&1; then
    umount -l "$part" 2>/dev/null; sleep 1
    findmnt -rn -S "$part" >/dev/null 2>&1 && die "Could not unmount $part. Close any file windows showing the stick, then run this again."
  fi
done < <(stick_parts)

if [[ $MODE == new ]]; then
  say "Installing Ventoy to $DEV ..."
  run bash -c "cd '$VENTOY_DIR' && printf 'y\ny\n' | bash ./Ventoy2Disk.sh -i '$DEV'" || die "Ventoy install failed"
  [[ -z "$DRY" ]] && { sleep 3; partprobe "$DEV" 2>/dev/null; udevadm settle 2>/dev/null; sleep 2; }
fi

MNT="$(mktemp -d)"
cleanup() { mountpoint -q "$MNT" 2>/dev/null && { sync; umount "$MNT"; }; rmdir "$MNT" 2>/dev/null; }
trap cleanup EXIT
run mount "$(part1)" "$MNT" || die "Could not mount the stick's data partition ($(part1))"

# ---- ISO + persistence + config ------------------------------------------------------------
if [[ -z "$DRY" ]]; then
  # replace older LoneStar ISOs (they are replaced, persistence.dat stays)
  for old in "$MNT"/lonestar-nix-*.iso; do [[ -f "$old" && "$(basename "$old")" != "$ISO_NAME" ]] && { say "Removing old $(basename "$old")"; rm -f "$old"; }; done
  need_mb=$(( $(stat -c %s "$ISO") / 1048576 + 64 ))
  [[ -f "$MNT/persistence.dat" ]] || need_mb=$(( need_mb + SIZE ))
  avail_mb="$(df --output=avail -B1M "$MNT" | tail -1 | tr -d ' ')"
  [[ "${avail_mb:-0}" -ge "$need_mb" ]] || die "Not enough room on the stick (${avail_mb} MB free, ${need_mb} MB needed)."
fi
say "Copying $ISO_NAME (takes a few minutes)..."
run cp "$ISO" "$MNT/$ISO_NAME" || die "Copy failed"

if [[ -f "$MNT/persistence.dat" ]]; then say "Keeping your existing persistence.dat"
else
  say "Creating persistence.dat (${SIZE} MB, label casper-rw) ..."
  run bash -c "cd '$MNT' && sh '$VENTOY_DIR/CreatePersistentImg.sh' -s '$SIZE' -l casper-rw" || die "Could not create the persistence file"
fi

say "Writing ventoy/ventoy.json ..."
if [[ -z "$DRY" ]]; then
  mkdir -p "$MNT/ventoy"
  python3 -I - "$MNT/ventoy/ventoy.json" "/$ISO_NAME" <<'PY'
import json, os, shutil, sys
p, iso = sys.argv[1], sys.argv[2]
cfg = {}
if os.path.exists(p):
    shutil.copy(p, p + ".bak")
    try: cfg = json.load(open(p))
    except Exception: cfg = {}
items = [i for i in cfg.get("persistence", []) if not str(i.get("image", "")).lower().startswith("/lonestar-nix-")]
items.append({"image": iso, "backend": "/persistence.dat"})
cfg["persistence"] = items
json.dump(cfg, open(p, "w"), indent=2)
PY
else echo "  [dry-run] ventoy.json: image /$ISO_NAME -> /persistence.dat"; fi

[[ -z "$DRY" ]] && { sync; umount "$MNT" && say "Stick unmounted - safe to remove."; }
echo
echo "Done. Boot the stick, pick LoneStar in the Ventoy menu, then choose 'boot with persistence'."
