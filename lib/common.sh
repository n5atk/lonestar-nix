#!/usr/bin/env bash
# Shared helpers for LoneStar *Nix build modules.

export DEBIAN_FRONTEND=noninteractive DEBCONF_NONINTERACTIVE_SEEN=true
export UCF_FORCE_CONFFOLD=1 NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1 APT_LISTCHANGES_FRONTEND=none
LOG_DIR="${LOG_DIR:-/var/log/lonestar-build}"
REPORT="$LOG_DIR/report.txt"
mkdir -p "$LOG_DIR"

# Never let dpkg stop and ask about config files during the build (keep the
# existing file, take the maintainer default otherwise). Removed by 90-cleanup.
if [[ $EUID -eq 0 && -d /etc/apt/apt.conf.d ]]; then
  cat > /etc/apt/apt.conf.d/99lonestar-build <<'APTCONF'
Dpkg::Options { "--force-confdef"; "--force-confold"; };
APT::Get::Assume-Yes "true";
Dpkg::Use-Pty "0";
APTCONF
fi

c_info=$'\e[1;34m'; c_ok=$'\e[1;32m'; c_warn=$'\e[1;33m'; c_err=$'\e[1;31m'; c_off=$'\e[0m'
info() { echo "${c_info}[*]${c_off} $*"; }
ok()   { echo "${c_ok}[+]${c_off} $*"; echo "OK    $*" >> "$REPORT"; }
warn() { echo "${c_warn}[!]${c_off} $*"; echo "WARN  $*" >> "$REPORT"; }
die()  { echo "${c_err}[x]${c_off} $*"; echo "FAIL  $*" >> "$REPORT"; exit 1; }

enabled() { [[ "${!1:-no}" == "yes" ]]; }

# Run apt-get with no chance of a hidden prompt: stdin closed, full output in
# apt.log, and a one-line live progress display so the build never looks frozen.
apt_run() {
  apt-get "$@" </dev/null 2>&1 | tee -a "$LOG_DIR/apt.log" | apt_progress
  return "${PIPESTATUS[0]}"
}
apt_progress() {
  local line n=0 start=$SECONDS
  while IFS= read -r line; do
    case "$line" in
      Get:*)                 n=$((n+1)); printf '\r\e[K    downloading  %d files  (%ds)' "$n" $((SECONDS-start)) ;;
      "Unpacking "*)         printf '\r\e[K    unpacking    %.60s' "${line#Unpacking }" ;;
      "Setting up "*)        printf '\r\e[K    setting up   %.60s' "${line#Setting up }" ;;
      "Processing triggers"*) printf '\r\e[K    %.70s' "$line" ;;
      *"update-initramfs"*|*"Generating grub"*) printf '\r\e[K    %.70s (can take a few minutes)' "$line" ;;
      E:*)                   printf '\r\e[K    %s\n' "$line" ;;
    esac
  done
  printf '\r\e[K'
}

# Ubuntu codename the Mint release is built on (noble for Mint 22.x, resolute for Mint 27).
ubuntu_codename() {
  . /etc/os-release
  echo "${UBUNTU_CODENAME:-${VERSION_CODENAME:-noble}}"
}

# Read a package list (ignores comments/blank lines).
read_list() { grep -vE '^\s*(#|$)' "$1" | awk '{print $1}'; }

# Install a list: try all at once, then fall back to one-by-one so a single
# renamed/missing package never sinks the whole build.
apt_install_list() {
  local list="$1" pkgs=()
  mapfile -t pkgs < <(read_list "$list")
  [[ ${#pkgs[@]} -eq 0 ]] && return 0
  info "Installing $(basename "$list") (${#pkgs[@]} packages)"
  if apt_run install -y --no-install-recommends "${pkgs[@]}"; then
    ok "$(basename "$list"): all packages installed"; return 0
  fi
  warn "$(basename "$list"): bulk install failed, retrying one at a time"
  local p
  for p in "${pkgs[@]}"; do
    if apt_run install -y --no-install-recommends "$p"; then
      ok "  $p"
    else
      warn "  $p not available on $(ubuntu_codename) - skipped"
    fi
  done
}

# Remove a package only if doing so would not take a Mint meta-package,
# the desktop, or the installer down with it.
safe_remove() {
  local p="$1"
  dpkg -s "$p" >/dev/null 2>&1 || return 0
  local sim
  sim="$(apt-get -s remove "$p" 2>/dev/null | awk -v p="$p" '/^Remv/ && $2 != p {print $2}')"
  if grep -qE '^(mint-meta-|cinnamon$|cinnamon-core$|ubiquity$|ubiquity-frontend|live-installer$|mintupdate$|mintsystem$)' <<<"$sim"; then
    warn "Not removing $p (would also remove: $(tr '\n' ' ' <<<"$sim"))"
    return 0
  fi
  apt_run remove -y --purge "$p" && ok "Removed $p" || warn "Could not remove $p"
}

# Replace a file owned by a package in a way that survives package updates.
divert_replace() {
  local target="$1" replacement="$2"
  [[ -e "$target" || -L "$target" ]] || return 0
  dpkg-divert --quiet --local --rename --add --divert "${target}.mint-orig" "$target" 2>/dev/null || true
  cp -f "$replacement" "$target"
}

# Latest GitHub release asset URL matching a regex.
github_asset() {
  local repo="$1" regex="$2"
  curl -fsSL "https://api.github.com/repos/$repo/releases/latest" \
    | grep -oE '"browser_download_url":\s*"[^"]+"' | cut -d'"' -f4 | grep -E "$regex" | head -1
}

fetch() { curl -fL --retry 3 --connect-timeout 20 -o "$2" "$1"; }
