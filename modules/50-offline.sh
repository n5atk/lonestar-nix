# Offline / grid-down tools. Big data (maps, Wikipedia) is fetched after
# install with `lonestar-offline-pack` so the ISO stays small.
enabled INSTALL_OFFLINE || return 0
apt_install_list "$KIT_DIR/packages/offline.list"
systemctl disable gpsd.socket gpsd.service >/dev/null 2>&1 || true

# Organic Maps - the everyday "Google Maps" style app: search, turn-by-turn directions,
# works with no internet. Ships with no maps; it offers to download the area you open
# (Texas is about 600 MB). From Flathub, system-wide. If the chroot can't reach Flathub,
# the Maps menu entry offers to install it later.
if enabled INSTALL_ORGANIC_MAPS && command -v flatpak >/dev/null; then
  flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo >>"$LOG_DIR/flatpak.log" 2>&1
  if flatpak install --system --noninteractive -y flathub app.organicmaps.desktop >>"$LOG_DIR/flatpak.log" 2>&1; then
    ok "Organic Maps installed (Flathub)"
  else
    warn "Organic Maps not installed now (Flathub unreachable) - Menu > Maps offers to install it later"
  fi
fi

# QMapShack is kept only for Garmin GPS work - give it a name that says so, so new users
# open Organic Maps instead. /usr/local/share/applications wins over /usr/share.
for f in /usr/share/applications/*[Qq][Mm]ap[Ss]hack*.desktop; do
  [[ -f "$f" ]] || continue
  mkdir -p /usr/local/share/applications
  sed -e 's/^Name=.*/Name=Garmin GPS tools (QMapShack)/' \
      -e 's/^GenericName=.*/GenericName=Garmin GPS tracks, routes and maps/' \
      -e 's/^Comment=.*/Comment=Advanced: tracks, waypoints and maps for Garmin GPS units. For everyday maps use Maps (Organic Maps)./' \
      -e '/^Name\[/d; /^GenericName\[/d; /^Comment\[/d' "$f" > "/usr/local/share/applications/$(basename "$f")"
  ok "QMapShack renamed in the menu: Garmin GPS tools"
done
true
