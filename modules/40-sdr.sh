# SDR receivers, satellites, CHIRP.
enabled INSTALL_SDR && apt_install_list "$KIT_DIR/packages/sdr.list"

if enabled INSTALL_SDRPP && ! command -v sdrpp >/dev/null; then
  code="$(ubuntu_codename)"
  url="https://github.com/AlexandreRouma/SDRPlusPlus/releases/download/nightly/sdrpp_ubuntu_${code}_amd64.deb"
  if fetch "$url" /tmp/sdrpp.deb 2>/dev/null; then
    apt_run install -y /tmp/sdrpp.deb && ok "SDR++ installed" || warn "SDR++ .deb failed"
    rm -f /tmp/sdrpp.deb
  else
    warn "No SDR++ nightly for $code yet - skipped"
  fi
fi

# CHIRP-next, installed once for every user via pipx into /opt/pipx.
if enabled INSTALL_CHIRP && [[ ! -x /usr/local/bin/chirp ]]; then
  base=https://archive.chirpmyradio.com/chirp_next
  ua="Mozilla/5.0 (X11; Linux x86_64) LoneStar-Nix-build"
  latest="$(curl -fsSL -A "$ua" "$base/" 2>/dev/null | grep -oE 'next-[0-9]{8}' | sort -u | tail -1)"
  whl=""; [[ -n "$latest" ]] && whl="$(curl -fsSL -A "$ua" "$base/$latest/" 2>/dev/null | grep -oE 'chirp-[0-9]{8}-py3-none-any\.whl' | head -1)"
  if [[ -n "$whl" ]] && fetch "$base/$latest/$whl" "/tmp/$whl"; then
    PIPX_HOME=/opt/pipx PIPX_BIN_DIR=/usr/local/bin pipx install --system-site-packages "/tmp/$whl" >>"$LOG_DIR/chirp.log" 2>&1 \
      && ok "CHIRP $latest installed" || warn "CHIRP install failed - see chirp.log"
    rm -f "/tmp/$whl"
  fi
  # The archive site sometimes blocks scripted downloads; fall back to CHIRP's
  # own source on GitHub (same code, installs the same way).
  if [[ ! -x /usr/local/bin/chirp ]]; then
    info "CHIRP archive unavailable - installing from github.com/kk7ds/chirp"
    PIPX_HOME=/opt/pipx PIPX_BIN_DIR=/usr/local/bin pipx install --system-site-packages \
      "git+https://github.com/kk7ds/chirp.git" >>"$LOG_DIR/chirp.log" 2>&1 \
      && ok "CHIRP installed from GitHub source" || warn "CHIRP install failed - see $LOG_DIR/chirp.log"
  fi
fi
true
