#!/usr/bin/env bash
# lonestar-finish-iso.sh - run on your HOST (not in Cubic) after Cubic generates the ISO.
#   bash lonestar-finish-iso.sh [cubic-project-folder]     (default: ~/lonestar-build)
# Finds the newest ISO in the project folder, names it lonestar-nix-<version>-amd64.iso,
# and writes SHA-256 and MD5 checksum files next to it.
set -euo pipefail
KIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lonestar.conf
source "$KIT_DIR/lonestar.conf"
PROJECT="${1:-$HOME/lonestar-build}"
[[ -d "$PROJECT" ]] || { echo "Project folder not found: $PROJECT"; echo "Usage: $0 /path/to/cubic-project"; exit 1; }

iso="$(find "$PROJECT" -maxdepth 1 -type f -name '*.iso' -printf '%T@ %p\n' | sort -rn | head -1 | cut -d' ' -f2-)"
[[ -n "$iso" ]] || { echo "No .iso found in $PROJECT - has Cubic finished generating?"; exit 1; }

target="$PROJECT/lonestar-nix-${DISTRO_VERSION}-amd64.iso"
size="$(du -h "$iso" | cut -f1)"
echo "Newest ISO:  $(basename "$iso")  ($size, $(date -r "$iso" '+%F %H:%M'))"

label="$(blkid -o value -s LABEL "$iso" 2>/dev/null || true)"
[[ -n "$label" ]] && echo "Disk label:  $label"

if [[ "$iso" != "$target" ]]; then
  if [[ -e "$target" ]]; then
    read -rp "$(basename "$target") already exists. Overwrite? [y/N] " a
    [[ "$a" =~ ^[Yy] ]] || exit 1
  fi
  mv -f "$iso" "$target"
  # Cubic's own checksum for the old name no longer applies
  rm -f "${iso%.iso}.md5" "${iso%.iso}.sha256"
  echo "Renamed to:  $(basename "$target")"
fi

cd "$PROJECT"
echo "Writing checksums..."
sha256sum "$(basename "$target")" > "$(basename "${target%.iso}").sha256"
md5sum    "$(basename "$target")" > "$(basename "${target%.iso}").md5"
echo
echo "Done:"
ls -lh "$(basename "$target")" "$(basename "${target%.iso}")".{sha256,md5} | awk '{print "  " $5 "\t" $9}'
echo
echo "Verify any copy later with:  sha256sum -c $(basename "${target%.iso}").sha256"
