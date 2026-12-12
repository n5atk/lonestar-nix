info "Cleaning up"
# LONESTAR_CONVERT=1 means this runs on an installed system (lonestar-convert.sh): never autoremove
# (it would remove things the owner installed) and never wipe /tmp (the owner's files may be there).
[[ -n "${LONESTAR_CONVERT:-}" ]] || apt_run -y autoremove --purge
# Release the build-time kernel hold so installed systems get kernel updates normally.
if [[ -f /var/lib/lonestar-kernel-hold ]]; then
  xargs -r apt-mark unhold < /var/lib/lonestar-kernel-hold >/dev/null && rm -f /var/lib/lonestar-kernel-hold
  ok "Kernel updates re-enabled for installed systems"
fi
# One kernel in the image = no doubt which one Cubic puts on the ISO (ISO builds only).
if [[ -z "${LONESTAR_CONVERT:-}" ]]; then
kernels="$(ls -1 /boot/vmlinuz-* 2>/dev/null | sed 's|/boot/vmlinuz-||' | tr '\n' ' ')"
nk="$(wc -w <<<"$kernels")"
if [[ "$nk" -eq 1 ]]; then ok "Live kernel: $kernels(Cubic Options -> Kernel: pick this one)"
else warn "More than one kernel in the image ($kernels) - in Cubic Options -> Kernel pick the OLDEST one (Mint's original)"; fi
fi
apt-get clean
[[ -n "${LONESTAR_CONVERT:-}" ]] || rm -rf /tmp/* /var/tmp/* /root/.cache 2>/dev/null
ok "Cleanup done"
rm -f /etc/apt/apt.conf.d/99lonestar-build
# The source-built repository only exists on the build machine (127.0.0.1). Installed systems must not
# keep pointing at it; their updates come from Mint and Ubuntu, and the higher version always wins.
if [[ -e /etc/apt/sources.list.d/lonestar-local.list ]]; then
  rm -f /etc/apt/sources.list.d/lonestar-local.list /etc/apt/keyrings/lonestar.gpg
  ok "Build-only local repository removed from apt sources"
fi
/usr/local/sbin/lonestar-apt-clean || true
# A daily driver must keep getting Mint + Ubuntu updates: check the official sources are intact.
if grep -rqsE '^[^#]*(packages\.linuxmint\.com|archive\.ubuntu\.com|security\.ubuntu\.com)' /etc/apt/sources.list /etc/apt/sources.list.d/; then
  ok "Official Mint/Ubuntu update sources present"
else
  warn "No official Mint/Ubuntu apt sources found - open Software Sources after install and pick a mirror"
fi
true
