# Refresh package lists, enable i386 for Wine, base tooling.
info "Updating package lists"
if enabled INSTALL_WINE_VARA; then
  dpkg --add-architecture i386 && ok "i386 architecture enabled (for Wine/VARA)"
fi
# Optional: your own packages built from Mint's source (tools/lonestar-source-build.sh).
# LOCAL_REPO_URL=http://127.0.0.1:8080 makes the build trust that repository. Normal apt
# rules apply: for each package the HIGHER version wins, so your rebuild is used while it is
# current, and a newer Mint version (Mint updates around Christmas) is never held back.
if [[ -n "${LOCAL_REPO_URL:-}" ]]; then
  info "Adding the LoneStar source-built repository ($LOCAL_REPO_URL)"
  install -d /etc/apt/keyrings
  curl -fsSL "$LOCAL_REPO_URL/lonestar-archive-keyring.gpg" -o /etc/apt/keyrings/lonestar.gpg || die "Could not fetch the repository key from $LOCAL_REPO_URL (is the repository being served?)"
  echo "deb [signed-by=/etc/apt/keyrings/lonestar.gpg] $LOCAL_REPO_URL $(. /etc/os-release; echo "${UBUNTU_CODENAME:-noble}") main" > /etc/apt/sources.list.d/lonestar-local.list
  LOCAL_REPO_USED=1
fi
apt_run update || die "apt-get update failed - check the chroot's network"
if [[ -n "${LOCAL_REPO_USED:-}" ]]; then
  apt_run -y dist-upgrade && ok "Source-built LoneStar packages installed" || warn "Could not install the source-built packages - see apt.log"
fi
apt_run install -y --no-install-recommends curl ca-certificates git librsvg2-bin
ok "Base tooling ready"
# Keep the live USB on the kernel Mint shipped and tested with this ISO. A kernel
# pulled in by the upgrade can leave the ISO unbootable. Held only during the build;
# 90-cleanup releases the hold, so installed systems still get kernel updates.
KPKGS=()
[[ -n "${LONESTAR_CONVERT:-}" ]] || mapfile -t KPKGS < <(dpkg-query -W -f='${Package} ${db:Status-Abbrev}\n' 'linux-image-*' 'linux-modules-*' 'linux-headers-*' 'linux-generic*' 'linux-signed-*' 'linux-hwe-*' 2>/dev/null | awk '$2 ~ /^ii/ {print $1}')
if [[ ${#KPKGS[@]} -gt 0 ]]; then
  apt-mark hold "${KPKGS[@]}" >/dev/null && printf '%s\n' "${KPKGS[@]}" > /var/lib/lonestar-kernel-hold
  ok "Live kernel kept as shipped: $(ls -1 /boot/vmlinuz-* 2>/dev/null | sed 's|/boot/vmlinuz-||' | tr '\n' ' ')"
fi
if enabled UPGRADE_SYSTEM; then
  info "Applying pending upgrades (first run on a fresh ISO: often 10-20 min)"
  apt_run -y full-upgrade && ok "System upgraded" || warn "Upgrade had problems - see apt.log"
else
  info "Skipping system upgrade (UPGRADE_SYSTEM=no)"
fi
