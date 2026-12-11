# Ham logging programs and propagation prediction.
if enabled INSTALL_LOGGING || enabled INSTALL_PROPAGATION; then
  apt_install_list "$KIT_DIR/packages/ham-logging-prop.list"
fi

# QLog: modern logbook (Hamlib CAT, LoTW/eQSL/Club Log/QRZ upload, WSJT-X/JS8 auto-logging).
if enabled INSTALL_LOGGING && ! command -v qlog >/dev/null; then
  if add-apt-repository -y ppa:foldyna/qlog >>"$LOG_DIR/apt.log" 2>&1 && apt_run update \
     && apt_run install -y qlog; then
    ok "QLog installed from ppa:foldyna/qlog"
  elif apt_run install -y qlog; then
    ok "QLog installed from Ubuntu archive"
  else
    warn "QLog unavailable for $(ubuntu_codename) - CQRLOG/KLog/Xlog are installed instead"
  fi
fi

# VOACAP: voacapl (engine) + pythonprop (GUI "voacapgui"). Not in Ubuntu 24.04's
# archive, so the installer tries apt, then Ubuntu's newer .debs (checked with apt
# first), then a source build with the legacy-Fortran flags gfortran 13 needs.
if enabled INSTALL_PROPAGATION && ! { command -v voacapl >/dev/null && command -v voacapgui >/dev/null; }; then
  info "Installing VOACAP (voacapl + pythonprop)..."
  if LOG_DIR="$LOG_DIR" bash "$KIT_DIR/overlay/usr/local/sbin/lonestar-voacap-install"; then
    ok "VOACAP installed ($(tail -1 "$LOG_DIR/voacap-install.log" | cut -d' ' -f3-))"
  else
    warn "VOACAP not installed - see $LOG_DIR/voacap-install.log (users can install it later from the VOACAP menu item)"
  fi
fi

# VOACAP needs its data files set up per user (makeitshfbc). Seed them for new
# users so the GUI opens straight away; existing users run makeitshfbc once.
if command -v voacapl >/dev/null && [[ ! -d /etc/skel/itshfbc ]]; then
  (cd /etc/skel && export HOME=/etc/skel; { command -v makeitshfbc >/dev/null && makeitshfbc; } || voacapl --makedirs) >/dev/null 2>&1 \
    && [[ -d /etc/skel/itshfbc ]] && ok "VOACAP data seeded for new users" \
    || warn "Could not seed ~/itshfbc (users can run 'makeitshfbc' once themselves)"
fi
true
