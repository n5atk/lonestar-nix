#!/usr/bin/env bash
# lonestar-cubic-boot.sh - set the live USB's user and computer name on the ISO's boot lines,
# and rename the boot menu entries from "Linux Mint 22.3 Cinnamon 64-bit" to "LoneStar *Nix <ver>".
#
# Linux Mint puts "username=mint hostname=mint" on every boot line of its ISO, and the
# boot line wins over everything inside the system - so the live session says mint@mint
# unless those lines change. They live in the Cubic project folder (outside the chroot),
# so this runs on the HOST, not in Cubic's terminal:
#
#   bash lonestar-cubic-boot.sh ~/lonestar-build          (your Cubic project folder)
#
# Run it after lonestar-setup.sh finishes, while Cubic still shows its terminal page,
# then click Next. Safe to run again; originals are kept in <project>/lonestar-boot-backup/.
set -uo pipefail
KIT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$KIT/lonestar.conf"
USER_NAME="${LIVE_USER:-lonestar}"; HOST_NAME="${LIVE_HOST:-lonestar}"
PROJECT="${1:-$PWD}"
[[ -d "$PROJECT" ]] || { echo "No such folder: $PROJECT"; exit 1; }
if [[ "${RENAME_LIVE_USER:-yes}" != yes ]]; then echo "RENAME_LIVE_USER is not yes in lonestar.conf - nothing to do."; exit 0; fi

# Boot menus of the ISO tree Cubic keeps (custom-disk/ in current Cubic, custom-live-iso/ in older).
mapfile -t CFGS < <(find "$PROJECT" \( -path "$PROJECT/custom-root" -o -path "$PROJECT/lonestar-boot-backup" \) -prune -o -type f \
  \( -path '*/boot/grub/*.cfg' -o -path '*/isolinux/*.cfg' -o -path '*/syslinux/*.cfg' \) -print 2>/dev/null)
[[ ${#CFGS[@]} -gt 0 ]] || { echo "No ISO boot menus found under $PROJECT - is this the Cubic project folder?"; exit 1; }

NAME_ESC="$(printf '%s %s' "${DISTRO_NAME:-LoneStar *Nix}" "${DISTRO_VERSION:-}" | sed 's/[&/\]/\\&/g; s/ *$//')"
changed=0
for f in "${CFGS[@]}"; do
  grep -qE 'boot=(casper|live)|Linux Mint' "$f" || continue
  # Backup outside the ISO tree (anything under custom-disk/ ends up on the ISO).
  bk="$PROJECT/lonestar-boot-backup/${f#"$PROJECT"/}"
  [[ -f "$bk" ]] || { mkdir -p "$(dirname "$bk")"; cp -p "$f" "$bk"; }
  before="$(md5sum < "$f")"
  # Replace existing names, then add any that are missing right after boot=casper / boot=live.
  sed -i -E \
    -e "s/(^|[[:space:]])username=[^[:space:]]+/\\1username=$USER_NAME/g" \
    -e "s/(^|[[:space:]])hostname=[^[:space:]]+/\\1hostname=$HOST_NAME/g" "$f"
  sed -i -E \
    -e "/oem-config/b" \
    -e "/boot=(casper|live)/{/[[:space:]]hostname=/!s/(boot=(casper|live))/\\1 hostname=$HOST_NAME/}" \
    -e "/boot=(casper|live)/{/[[:space:]]username=/!s/(boot=(casper|live))/\\1 username=$USER_NAME/}" "$f"
  # Menu text only (menuentry titles / isolinux labels) - file paths and --class stay as they are.
  sed -i -E "/^[[:space:]]*(menuentry|submenu|menu label|label)/s/Linux Mint( [0-9][0-9.]*)?( (Cinnamon|MATE|Xfce))?( 64-bit)?/$NAME_ESC/g" "$f"
  if [[ "$(md5sum < "$f")" != "$before" ]]; then echo "updated: ${f#"$PROJECT"/}"; changed=1
  else echo "already set: ${f#"$PROJECT"/}"; fi
done
# OEM (manufacturer) entries create their own user, so they're left as Mint made them.
lines="$(grep -hE 'boot=(casper|live)' "${CFGS[@]}" | grep -v oem-config | grep -c .)"
good="$(grep -hE 'boot=(casper|live)' "${CFGS[@]}" | grep -v oem-config | grep -E "username=$USER_NAME( |$)" | grep -cE "hostname=$HOST_NAME( |$)")"
echo "Live boot lines: $good of $lines use $USER_NAME@$HOST_NAME."
left="$(cat "${CFGS[@]}" | grep -cE '^[[:space:]]*(menuentry|menu label).*Linux Mint')"
[[ "${left:-0}" -eq 0 ]] && echo "Boot menu says: ${DISTRO_NAME} ${DISTRO_VERSION}" || echo "Note: $left menu entries still mention Linux Mint (edit them in Cubic's Boot tab if you like)."
[[ "$good" -eq "$lines" && "$lines" -gt 0 ]] || { echo "Some boot lines weren't changed - check Cubic's Boot tab."; exit 1; }
[[ $changed -eq 1 ]] && echo "Now click Next in Cubic. The Boot tab will show the new lines."
exit 0
