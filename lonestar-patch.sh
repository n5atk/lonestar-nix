#!/usr/bin/env bash
# lonestar-patch.sh - bring an INSTALLED LoneStar *Nix up to date with a newer kit,
# without remaking the ISO or reinstalling.
#
#   cd <unzipped kit folder>
#   sudo bash lonestar-patch.sh --check       # just list what would change
#   sudo bash lonestar-patch.sh               # apply (backs up every file it replaces)
#   sudo bash lonestar-patch.sh --all         # also system files (menus, udev, systemd, schemas, plymouth)
#   sudo bash lonestar-patch.sh --rollback    # put back the files from the last patch
#
# What it updates: the lonestar-* programs, the Shack, radio detection, templates, menu entries,
# the sudo rule. What it does NOT touch: your settings (~/.config/lonestar, station.conf, radio
# memory), installed programs (Wine, VARA, Pat, ...), the OS version number.
# New downloaded programs (Data2G, MeshChat, ...) still need a rebuilt ISO or a manual install;
# the patch tells you which ones are missing.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OV="$HERE/overlay"
BK_ROOT="${LONESTAR_BACKUP_ROOT:-/var/backups/lonestar-patch}"
ROOT="${LONESTAR_ROOT:-}"            # empty = the real system (tests point it at a sandbox)
mode=apply; all=""
for a in "$@"; do
  case "$a" in
    --check|-n) mode=check ;;
    --all) all=1 ;;
    --rollback) mode=rollback ;;
    -h|--help) sed -n 2,16p "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $a (try --help)"; exit 2 ;;
  esac
done
[[ $EUID -eq 0 || -n "$ROOT" ]] || { echo "Run with sudo:  sudo bash $0 $*"; exit 1; }

# ---- rollback ----
if [[ $mode == rollback ]]; then
  last="$(ls -1d "$BK_ROOT"/*/ 2>/dev/null | sort | tail -1)"
  [[ -n "$last" ]] || { echo "No patch backup found in $BK_ROOT"; exit 1; }
  echo "Restoring files saved in $last"
  ( cd "$last/files" 2>/dev/null && find . -type f -print0 | while IFS= read -r -d '' f; do
      mkdir -p "$ROOT/$(dirname "$f")"; cp -p "$f" "$ROOT/$f"; echo "  restored /${f#./}"; done )
  # files the patch added (no earlier copy) are removed again
  [[ -f "$last/added.list" ]] && while IFS= read -r f; do rm -f "$ROOT/$f"; echo "  removed /$f"; done < "$last/added.list"
  [[ -z "$ROOT" ]] && { update-desktop-database -q /usr/share/applications 2>/dev/null; glib-compile-schemas /usr/share/glib-2.0/schemas 2>/dev/null; }
  echo "Rolled back."; exit 0
fi

[[ -d "$OV" ]] || { echo "No overlay/ folder next to this script - run it from the unzipped kit folder."; exit 1; }
new_ver="$(sed -nE 's/^DISTRO_VERSION="([^"]+)".*/\1/p' "$HERE/lonestar.conf" | head -1)"
old_ver="$(sed -nE 's/^LONESTAR_VERSION="?([^"]+)"?$/\1/p' "$ROOT/usr/lib/os-release" 2>/dev/null | head -1)"
echo "LoneStar patch: installed ${old_ver:-unknown}  ->  kit ${new_ver:-?}"

# Safe set by default; --all adds the system-level pieces.
SAFE='^(usr/local/bin|usr/local/sbin|usr/share/lonestar|usr/share/applications|etc/lonestar|etc/sudoers\.d|etc/skel)/'
SYSTEM='^(etc/xdg|etc/apt/apt\.conf\.d|etc/udev|etc/systemd|usr/share/glib-2\.0|usr/share/plymouth|usr/share/backgrounds|usr/share/cinnamon-background-properties|usr/share/desktop-directories)/'

changed=(); added=()
while IFS= read -r -d '' f; do
  rel="${f#"$OV"/}"
  [[ "$rel" =~ $SAFE || ( -n "$all" && "$rel" =~ $SYSTEM ) ]] || continue
  dst="$ROOT/$rel"
  if [[ ! -e "$dst" ]]; then added+=("$rel")
  elif ! cmp -s "$f" "$dst"; then changed+=("$rel"); fi
done < <(find "$OV" -type f -print0 | sort -z)

echo "  ${#changed[@]} file(s) differ, ${#added[@]} new"
for r in "${changed[@]}"; do echo "  update  /$r"; done
for r in "${added[@]}";   do echo "  add     /$r"; done

# Programs the new kit downloads at build time - report which are missing here.
miss=()
for t in "data2g:/opt/data2g/data2g" "ragtime:/usr/local/bin/ragtime" "meshchat:/usr/local/bin/meshchat" \
         "linbpq:/opt/linbpq/linbpq" "chirp:/usr/local/bin/chirp" "ardopcf:/usr/local/bin/ardopcf"; do
  [[ -e "$ROOT${t#*:}" ]] || miss+=("${t%%:*}")
done
[[ ${#miss[@]} -gt 0 ]] && echo "  not installed here (needs a rebuilt ISO or a manual install): ${miss[*]}"

if [[ $mode == check ]]; then echo "Check only - nothing changed."; exit 0; fi
if [[ ${#changed[@]} -eq 0 && ${#added[@]} -eq 0 ]]; then echo "Already up to date."; exit 0; fi

# ---- apply ----
bk="$BK_ROOT/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$bk/files"
for r in "${changed[@]}"; do mkdir -p "$bk/files/$(dirname "$r")"; cp -p "$ROOT/$r" "$bk/files/$r"; done
: > "$bk/added.list"; for r in "${added[@]}"; do echo "$r" >> "$bk/added.list"; done
for r in "${changed[@]}" "${added[@]}"; do
  mkdir -p "$ROOT/$(dirname "$r")"; cp --no-preserve=ownership "$OV/$r" "$ROOT/$r"
  case "$r" in usr/local/bin/*|usr/local/sbin/*) chmod 755 "$ROOT/$r" ;; esac
done
# sudo rule: must be root-owned 0440 and valid, or it is put back
sr="$ROOT/etc/sudoers.d/lonestar-ax25"
if [[ -f "$sr" ]]; then
  chown root:root "$sr" 2>/dev/null; chmod 440 "$sr"
  if command -v visudo >/dev/null && ! visudo -cf "$sr" >/dev/null 2>&1; then
    echo "  sudo rule invalid - restoring the old one"
    if [[ -f "$bk/files/etc/sudoers.d/lonestar-ax25" ]]; then cp -p "$bk/files/etc/sudoers.d/lonestar-ax25" "$sr"; else rm -f "$sr"; fi
  fi
fi
# desktop icons for the user who ran sudo
if [[ -z "$ROOT" && -n "${SUDO_USER:-}" ]]; then
  uh="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
  for n in lonestar-shack lonestar-shack-stop; do
    [[ -f "$uh/Desktop/$n.desktop" ]] && cmp -s "/usr/share/applications/$n.desktop" "$uh/Desktop/$n.desktop" || {
      [[ -d "$uh/Desktop" && -f "/usr/share/applications/$n.desktop" ]] && install -o "$SUDO_USER" -m 755 "/usr/share/applications/$n.desktop" "$uh/Desktop/"; }
  done
fi
if [[ -z "$ROOT" ]]; then
  printf '%s\n' "${changed[@]}" "${added[@]}" | grep -q '^usr/share/glib-2.0/' && glib-compile-schemas /usr/share/glib-2.0/schemas 2>/dev/null
  printf '%s\n' "${changed[@]}" "${added[@]}" | grep -q '^etc/udev/' && udevadm control --reload 2>/dev/null
  printf '%s\n' "${changed[@]}" "${added[@]}" | grep -q '^etc/systemd/' && systemctl daemon-reload 2>/dev/null
  update-desktop-database -q /usr/share/applications 2>/dev/null
fi
[[ -z "$ROOT" && -n "$all" && -x /usr/local/sbin/lonestar-rebrand ]] && /usr/local/sbin/lonestar-rebrand | sed 's/^/  /'
mkdir -p "$ROOT/etc/lonestar"
echo "${new_ver:-?} $(date -u +%FT%TZ)" >> "$ROOT/etc/lonestar/patch-history"
echo "Done: $(( ${#changed[@]} + ${#added[@]} )) file(s) updated. Backup: $bk"
echo "Close and reopen LoneStar Shack to use the new version. Undo with: sudo bash $0 --rollback"
