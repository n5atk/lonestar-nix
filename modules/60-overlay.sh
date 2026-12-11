# Copy LoneStar files into the image and apply system settings.
info "Copying overlay files"
cp -r --no-preserve=ownership "$KIT_DIR/overlay/." /
chmod 755 /usr/local/bin/lonestar-*
chmod 755 /usr/local/sbin/lonestar-* 2>/dev/null
# Desktop icons for every new user (and the live session user): LoneStar Shack + Stop LoneStar Shack
mkdir -p /etc/skel/Desktop
for n in lonestar-shack lonestar-shack-stop; do install -m 755 "/usr/share/applications/$n.desktop" /etc/skel/Desktop/; done
ok "Shack icons added to the desktop for new users"
sed -i "s/@VERSION@/$DISTRO_VERSION/" /usr/share/lonestar/LoneStar-Programs.txt
install -m 644 /usr/share/lonestar/LoneStar-Programs.txt "/etc/skel/Desktop/LoneStar Programs Guide.txt"
# Licenses and the source offer, where people look for them (/usr/share/doc/lonestar-nix)
install -d /usr/share/doc/lonestar-nix && cp /usr/share/lonestar/legal/* /usr/share/doc/lonestar-nix/
chown root:root /etc/sudoers.d/lonestar-ax25 && chmod 440 /etc/sudoers.d/lonestar-ax25
if ! visudo -cf /etc/sudoers.d/lonestar-ax25 >/dev/null; then
  rm -f /etc/sudoers.d/lonestar-ax25; warn "sudoers rule invalid - removed (AX.25 will ask for a password)"
fi
# Default wallpaper path used by the gschema override
ln -sf /usr/share/lonestar/branding/lonestar-wallpaper.png /usr/share/backgrounds/lonestar/lonestar-default.png
ok "Overlay installed"

# New users get radio-hardware groups automatically.
if ! grep -q '^EXTRA_GROUPS=.*dialout' /etc/adduser.conf; then
  sed -i 's/^#\?EXTRA_GROUPS=.*/EXTRA_GROUPS="audio video plugdev users dialout netdev"/; s/^#\?ADD_EXTRA_GROUPS=.*/ADD_EXTRA_GROUPS=1/' /etc/adduser.conf
  ok "adduser: new users join dialout/plugdev/audio"
fi
# The installer's first user may bypass adduser.conf - first-run wizard checks too.

if enabled DISABLE_MODEMMANAGER; then
  systemctl mask ModemManager.service >/dev/null 2>&1 && ok "ModemManager masked (stops it grabbing radio serial ports)"
fi
if enabled REMOVE_BRLTTY; then
  safe_remove brltty
fi

# Make sure no radio daemon autostarts - LoneStar Shack owns them.
for svc in direwolf rigctld gpsd; do systemctl disable "$svc" >/dev/null 2>&1 || true; done
# Installed systems: drop the install USB (cdrom:) from apt sources at boot so updates just work.
systemctl enable lonestar-apt-clean.service >/dev/null 2>&1 && ok "Install-USB apt source cleanup enabled"

glib-compile-schemas /usr/share/glib-2.0/schemas && ok "Desktop defaults compiled"
update-desktop-database -q /usr/share/applications 2>/dev/null || true

# Light-touch name change: PRETTY_NAME only. ID stays "linuxmint" so Update
# Manager, mintsources and the installer keep working.
if [[ -f /usr/lib/os-release ]]; then
  sed -i "s|^PRETTY_NAME=.*|PRETTY_NAME=\"$DISTRO_NAME $DISTRO_VERSION\"|" /usr/lib/os-release
  grep -q '^LONESTAR_VERSION=' /usr/lib/os-release || echo "LONESTAR_VERSION=\"$DISTRO_VERSION\"" >> /usr/lib/os-release
fi
# Boot menu name, so a Mint + LoneStar dual boot shows "LoneStar *Nix", not two "Linux Mint"
# entries. Mint's GRUB scripts take it from GRUB_TITLE in /etc/linuxmint/info (GRUB_DISTRIBUTOR
# is forced to "Ubuntu" for the EFI folder, so it can't be used). Other systems' menus
# (os-prober) read DISTRIB_DESCRIPTION. ID/CODENAME/RELEASE stay Mint's, so updates still work.
if [[ -f /etc/linuxmint/info ]]; then
  sed -i -E "s|^(GRUB_TITLE=[\"']?)[^\"']*([\"']?)$|\\1$DISTRO_NAME $DISTRO_VERSION\\2|" /etc/linuxmint/info
fi
if [[ -f /etc/lsb-release ]]; then
  sed -i "s|^DISTRIB_DESCRIPTION=.*|DISTRIB_DESCRIPTION=\"$DISTRO_NAME $DISTRO_VERSION\"|" /etc/lsb-release
fi
printf '%s %s \\n \\l\n\n' "$DISTRO_NAME" "$DISTRO_VERSION" > /etc/issue
printf '%s %s\n' "$DISTRO_NAME" "$DISTRO_VERSION" > /etc/issue.net
ok "OS name set to $DISTRO_NAME $DISTRO_VERSION"
true
