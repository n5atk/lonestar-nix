#!/usr/bin/env bash
# LoneStar *Nix - run this as root inside Cubic's chroot terminal.
#   cd /root/lonestar-nix && bash lonestar-setup.sh
# Re-running is safe: every module is idempotent.
# Run a single module:  bash lonestar-setup.sh 30-winlink-packet
set -uo pipefail

KIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export KIT_DIR
# shellcheck source=lonestar.conf
source "$KIT_DIR/lonestar.conf"
# shellcheck source=lib/common.sh
source "$KIT_DIR/lib/common.sh"

[[ $EUID -eq 0 ]] || die "Run as root (Cubic's chroot terminal already is)."
[[ -f /etc/linuxmint/info ]] || warn "/etc/linuxmint/info not found - is this a Linux Mint chroot?"

: > "$REPORT"
echo
info "Building ${DISTRO_NAME} ${DISTRO_VERSION} on $(ubuntu_codename) - kit: $KIT_DIR"
info "In Cubic, set the ISO version to ${DISTRO_VERSION}; afterwards run lonestar-finish-iso.sh on the host."
echo "LoneStar *Nix build report - $(date -u '+%Y-%m-%d %H:%M UTC') - base: $(ubuntu_codename)" >> "$REPORT"

modules=("$KIT_DIR"/modules/*.sh)
if [[ $# -gt 0 ]]; then
  modules=()
  for m in "$@"; do modules+=("$KIT_DIR/modules/${m%.sh}.sh"); done
fi

for m in "${modules[@]}"; do
  [[ -f "$m" ]] || { warn "No such module: $m"; continue; }
  echo; info "===== $(basename "$m") ====="
  # shellcheck disable=SC1090
  ( source "$m" ) || warn "Module $(basename "$m"): its last step returned an error (see the lines above and $LOG_DIR)"
done

echo
info "Build report ($REPORT):"
grep -E '^(WARN|FAIL)' "$REPORT" || ok "No warnings."
echo
info "Done. Next, on the HOST (normal terminal, from the kit folder):"
info "   bash lonestar-cubic-boot.sh <your Cubic project folder>    (live user lonestar@lonestar + boot menu name)"
info "Then in Cubic: Next -> Options -> Kernel: pick the 'Live kernel' named above -> Generate."
