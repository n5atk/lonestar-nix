# Direwolf, AX.25, Xastir, Pat Winlink, Mercury and ARDOP HF modems, QtSoundModem + QtTermTCP, YAAC.
enabled INSTALL_WINLINK || return 0
apt_install_list "$KIT_DIR/packages/ham-winlink-packet.list"

# Direwolf and AX.25 must never auto-start: LoneStar Shack starts them on demand.
for svc in direwolf.service ax25.service; do
  systemctl disable "$svc" >/dev/null 2>&1 || true
done

# Pat Winlink client
if enabled INSTALL_PAT && ! command -v pat >/dev/null; then
  url="$(github_asset la5nta/pat 'linux_amd64\.deb$')"
  if [[ -n "$url" ]] && fetch "$url" /tmp/pat.deb; then
    apt_run install -y /tmp/pat.deb && ok "Pat installed ($(basename "$url"))" || warn "Pat .deb failed to install"
    rm -f /tmp/pat.deb
  else
    warn "Could not download Pat from GitHub"
  fi
fi

# Mercury HF modem (Rhizomatica HERMES) - headless build from source.
# Rhizomatica's apt repo targets Debian 13 only, so we compile on the Ubuntu base.
if enabled BUILD_MERCURY && ! command -v mercury >/dev/null; then
  src=/usr/local/src/mercury
  rm -rf "$src"
  if git clone --depth 1 https://github.com/Rhizomatica/mercury.git "$src" >>"$LOG_DIR/mercury.log" 2>&1; then
    (
      cd "$src" || exit 1
      make -j"$(nproc)" >>"$LOG_DIR/mercury.log" 2>&1 || exit 1
      make install PREFIX=/usr/local >>"$LOG_DIR/mercury.log" 2>&1 || {
        bin="$(find . -maxdepth 2 -type f -name mercury -perm -u+x | head -1)"
        [[ -n "$bin" ]] && install -m755 "$bin" /usr/local/bin/mercury
      }
      mkdir -p /usr/local/share/mercury
      cp -f mercury.ini.example /usr/local/share/mercury/ 2>/dev/null || true
    )
    command -v mercury >/dev/null && ok "Mercury built and installed" || warn "Mercury build failed - see $LOG_DIR/mercury.log"
  else
    warn "Could not clone Mercury"
  fi
fi

# ARDOP HF modem (ardopcf) - open-source HF Winlink modem; Pat talks to it on TCP 8515.
if enabled BUILD_ARDOP && ! command -v ardopcf >/dev/null; then
  src=/usr/local/src/ardop; rm -rf "$src"
  if git clone --depth 1 https://github.com/pflarue/ardop.git "$src" >>"$LOG_DIR/ardop.log" 2>&1 &&
     make -C "$src" -j"$(nproc)" >>"$LOG_DIR/ardop.log" 2>&1 && [[ -x "$src/ardopcf" ]]; then
    install -m755 "$src/ardopcf" /usr/local/bin/ardopcf
  else
    # Fallback: the prebuilt Linux binary from the latest GitHub release.
    url="$(github_asset pflarue/ardop '[Ll]inux' | grep -viE 'arm|aarch|\.(zip|gz)$' | head -1)"
    [[ -n "$url" ]] && fetch "$url" /tmp/ardopcf && install -m755 /tmp/ardopcf /usr/local/bin/ardopcf
    rm -f /tmp/ardopcf
  fi
  if ardopcf -h >/dev/null 2>&1 || command -v ardopcf >/dev/null; then ok "ARDOP (ardopcf) installed"
  else rm -f /usr/local/bin/ardopcf; warn "ARDOP build failed - see $LOG_DIR/ardop.log"; fi
fi

# QtSoundModem (G8BPQ's Linux version of UZ7HO SoundModem: 1200 bd FM / 300 bd HF packet,
# KISS on 8100, AGW on 8000) and QtTermTCP (packet terminal). Built from source with Qt5;
# G8BPQ's prebuilt 64-bit binaries are the fallback. Both keep their .ini in the folder
# they start in, so /usr/local/bin/qtsoundmodem and qttermtcp start them in ~/.config/lonestar/.
g8bpq_build() {   # g8bpq_build <repo> <binary name> <fallback url>
  local repo="$1" name="$2" url="$3" src="/usr/local/src/$1" qm bin
  local dest=/usr/local/lib/lonestar/$2
  [[ -x "$dest" ]] && return 0
  mkdir -p /usr/local/lib/lonestar; rm -rf "$src"
  qm="$(command -v /usr/lib/qt5/bin/qmake qmake 2>/dev/null | head -1)"
  if [[ -n "$qm" ]] && git clone --depth 1 "https://github.com/g8bpq/$repo.git" "$src" >>"$LOG_DIR/$repo.log" 2>&1 &&
     ( cd "$src" && "$qm" >>"$LOG_DIR/$repo.log" 2>&1 && make -j"$(nproc)" >>"$LOG_DIR/$repo.log" 2>&1 ); then
    bin="$(find "$src" -maxdepth 2 -type f -perm -u+x -name "$name" | head -1)"
    [[ -n "$bin" ]] && install -m755 "$bin" "$dest"
  fi
  if [[ ! -x "$dest" ]] && fetch "$url" "/tmp/$name"; then
    install -m755 "/tmp/$name" "$dest"; rm -f "/tmp/$name"
  fi
  if [[ -x "$dest" ]]; then ok "$name installed"; else warn "$name build failed - see $LOG_DIR/$repo.log"; fi
}
if enabled BUILD_QTSOUNDMODEM; then
  g8bpq_build QtSoundModem QtSoundModem http://www.cantab.net/users/john.wiseman/Downloads/Beta/QtSoundModem64
  g8bpq_build QtTermTCP QtTermTCP http://www.cantab.net/users/john.wiseman/Downloads/QtTermTCP64
fi

# LinBPQ (G8BPQ) - packet node, mailbox/BBS, chat and Winlink RMS gateway. One binary;
# LoneStar Shack runs it from ~/.config/lonestar/linbpq with a config made from
# /etc/lonestar/bpq32.cfg.template.
if enabled INSTALL_LINBPQ && [[ ! -x /opt/linbpq/linbpq ]]; then
  mkdir -p /opt/linbpq
  for u in http://www.cantab.net/users/john.wiseman/Downloads/linbpq64 \
           http://www.cantab.net/users/john.wiseman/Downloads/Beta/linbpq64; do
    fetch "$u" /tmp/linbpq >>"$LOG_DIR/linbpq.log" 2>&1 && file /tmp/linbpq 2>/dev/null | grep -q ELF && break
    rm -f /tmp/linbpq
  done
  if [[ -f /tmp/linbpq ]]; then install -m755 /tmp/linbpq /opt/linbpq/linbpq; rm -f /tmp/linbpq; ok "LinBPQ installed to /opt/linbpq"
  else warn "Could not download LinBPQ (cantab.net) - packet node/BBS left out"; fi
fi

# Data2G - open-source HF data modem (VARA-compatible TNC on 8300/8301, KISS on 8100).
# Its Linux build needs Qt 6.8, newer than Mint 22 has, so the official release
# (self-contained: own Qt and Hamlib) is unpacked to /opt/data2g. /opt/data2g/data2g opens
# the GUI; "data2g host ..." runs it headless.
if enabled INSTALL_DATA2G && [[ ! -x /opt/data2g/data2g ]]; then
  url="$(github_asset arodland/Data2G 'linux-x86_64\.tar\.gz$')"
  if [[ -n "$url" ]] && fetch "$url" /tmp/data2g.tgz >>"$LOG_DIR/data2g.log" 2>&1; then
    rm -rf /opt/data2g; tar xzf /tmp/data2g.tgz -C /opt >>"$LOG_DIR/data2g.log" 2>&1
  fi
  if [[ ! -x /opt/data2g/data2g ]]; then   # fallback: the AppImage, unpacked (no FUSE needed)
    url="$(github_asset arodland/Data2G 'linux-x86_64\.AppImage$')"
    if [[ -n "$url" ]] && fetch "$url" /tmp/data2g.AppImage >>"$LOG_DIR/data2g.log" 2>&1; then
      chmod +x /tmp/data2g.AppImage
      ( cd /tmp && rm -rf squashfs-root && ./data2g.AppImage --appimage-extract >/dev/null 2>&1 ) &&
        rm -rf /opt/data2g && mv /tmp/squashfs-root /opt/data2g &&
        printf '#!/bin/sh\nexec /opt/data2g/AppRun "$@"\n' > /opt/data2g/data2g && chmod 755 /opt/data2g/data2g
    fi
  fi
  rm -rf /tmp/data2g.tgz /tmp/data2g.AppImage /tmp/squashfs-root
  if [[ -x /opt/data2g/data2g ]]; then
    chmod -R a+rX /opt/data2g
    ln -sf /opt/data2g/data2g /usr/local/bin/data2g
    printf '#!/bin/sh\nexec /opt/data2g/data2g host "$@"\n' > /usr/local/bin/data2g-host; chmod 755 /usr/local/bin/data2g-host
    ok "Data2G modem installed to /opt/data2g"
  else
    warn "Could not download Data2G (github.com/arodland/Data2G) - left out"
  fi
fi

# Ragtime - chat, file transfer and voice messages over Data2G (AG7EW). The release
# AppImage needs glibc 2.39 = Mint 22; unpacked to /opt/ragtime. If there is no release,
# it is built from source (C++/wxWidgets/CMake).
if enabled INSTALL_RAGTIME && [[ ! -x /usr/local/bin/ragtime ]]; then
  url=""
  for repo in baitisj/ragtime arodland/ragtime; do
    url="$(github_asset "$repo" 'x86_64\.AppImage$')"; [[ -n "$url" ]] && break
  done
  if [[ -n "$url" ]] && fetch "$url" /tmp/ragtime.AppImage >>"$LOG_DIR/ragtime.log" 2>&1; then
    chmod +x /tmp/ragtime.AppImage
    ( cd /tmp && rm -rf squashfs-root && ./ragtime.AppImage --appimage-extract >/dev/null 2>&1 ) &&
      rm -rf /opt/ragtime && mv /tmp/squashfs-root /opt/ragtime && chmod -R a+rX /opt/ragtime
  fi
  rm -rf /tmp/ragtime.AppImage /tmp/squashfs-root
  if [[ -x /opt/ragtime/AppRun ]]; then
    printf '#!/bin/sh\nexec /opt/ragtime/AppRun "$@"\n' > /usr/local/bin/ragtime
  else
    info "No Ragtime AppImage - building from source"
    src=/usr/local/src/ragtime; rm -rf "$src"
    apt_run install -y --no-install-recommends build-essential cmake pkg-config libwxgtk3.2-dev libgtk-3-dev \
      libhamlib-dev libpipewire-0.3-dev libopenjp2-7-dev libwebp-dev libheif-dev libheif-plugin-libde265 \
      python3-numpy >>"$LOG_DIR/ragtime.log" 2>&1
    if git clone --depth 1 https://github.com/baitisj/ragtime.git "$src" >>"$LOG_DIR/ragtime.log" 2>&1 &&
       cmake -S "$src" -B "$src/build" -DCMAKE_BUILD_TYPE=Release >>"$LOG_DIR/ragtime.log" 2>&1 &&
       cmake --build "$src/build" -j"$(nproc)" >>"$LOG_DIR/ragtime.log" 2>&1 && [[ -x "$src/build/app/ragtime" ]]; then
      mkdir -p /usr/local/lib/lonestar
      install -m755 "$src/build/app/ragtime" /usr/local/lib/lonestar/ragtime
      printf '#!/bin/sh\nexec /usr/local/lib/lonestar/ragtime "$@"\n' > /usr/local/bin/ragtime
    fi
  fi
  if [[ -f /usr/local/bin/ragtime ]]; then chmod 755 /usr/local/bin/ragtime; ok "Ragtime installed"
  else warn "Ragtime install failed - see $LOG_DIR/ragtime.log"; fi
fi

# Reticulum MeshChat (Liam Cottle, MIT) - encrypted mesh messaging, voice calls and file
# transfer over Reticulum: LAN/Wi-Fi, internet, LoRa RNodes or packet radio. The release is an
# Electron AppImage; unpacked to /opt/meshchat (no FUSE). Its own Reticulum is built in.
if enabled INSTALL_MESHCHAT && [[ ! -x /usr/local/bin/meshchat ]]; then
  url="$(github_asset liamcottle/reticulum-meshchat '([Ll]inux|x86_64|amd64)[^/]*\.AppImage$')"
  [[ -n "$url" ]] || url="$(github_asset liamcottle/reticulum-meshchat '\.AppImage$')"
  if [[ -n "$url" ]] && fetch "$url" /tmp/meshchat.AppImage >>"$LOG_DIR/meshchat.log" 2>&1; then
    chmod +x /tmp/meshchat.AppImage
    ( cd /tmp && rm -rf squashfs-root && ./meshchat.AppImage --appimage-extract >/dev/null 2>&1 ) &&
      rm -rf /opt/meshchat && mv /tmp/squashfs-root /opt/meshchat && chmod -R a+rX /opt/meshchat
    # Electron's sandbox helper must be root-owned and setuid, or the app refuses to start.
    [[ -f /opt/meshchat/chrome-sandbox ]] && chown root:root /opt/meshchat/chrome-sandbox && chmod 4755 /opt/meshchat/chrome-sandbox
  fi
  rm -rf /tmp/meshchat.AppImage /tmp/squashfs-root
  if [[ -x /opt/meshchat/AppRun ]]; then
    printf '#!/bin/sh\nexec /opt/meshchat/AppRun "$@"\n' > /usr/local/bin/meshchat
  else   # fallback: the .deb, if the release has one
    url="$(github_asset liamcottle/reticulum-meshchat '(amd64|x86_64)[^/]*\.deb$')"
    if [[ -n "$url" ]] && fetch "$url" /tmp/meshchat.deb >>"$LOG_DIR/meshchat.log" 2>&1 &&
       apt_run install -y /tmp/meshchat.deb >>"$LOG_DIR/meshchat.log" 2>&1; then
      bin="$(dpkg -L "$(dpkg-deb -f /tmp/meshchat.deb Package)" 2>/dev/null | grep -E '/(bin/)?[Rr]eticulum[^/]*$|/meshchat$' | head -1)"
      [[ -n "$bin" ]] && printf '#!/bin/sh\nexec "%s" "$@"\n' "$bin" > /usr/local/bin/meshchat
    fi
    rm -f /tmp/meshchat.deb
  fi
  if [[ -f /usr/local/bin/meshchat ]]; then
    chmod 755 /usr/local/bin/meshchat
    # Hide the app's own menu entry (if the .deb added one); LoneStar's entry stays.
    for f in /usr/share/applications/*eticulum*eshchat*.desktop /usr/share/applications/*meshchat*.desktop; do
      [[ -f "$f" && "$f" != *lonestar* ]] && { grep -q '^NoDisplay=' "$f" || echo 'NoDisplay=true' >> "$f"; }
    done
    ok "Reticulum MeshChat installed"
  else
    warn "Could not download Reticulum MeshChat (github.com/liamcottle/reticulum-meshchat) - left out"
  fi
fi

# YAAC (Yet Another APRS Client) - Java, unzipped to /opt.
if enabled INSTALL_YAAC && [[ ! -f /opt/YAAC/YAAC.jar ]]; then
  if fetch https://www.ka2ddo.org/ka2ddo/YAAC.zip /tmp/YAAC.zip; then
    mkdir -p /opt/YAAC && unzip -oq /tmp/YAAC.zip -d /opt/YAAC && ok "YAAC installed to /opt/YAAC"
    rm -f /tmp/YAAC.zip
  else
    warn "Could not download YAAC"
  fi
fi
true
