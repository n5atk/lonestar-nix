# Strip Linux Mint pictures/logos and put LoneStar art in their place.
enabled STRIP_MINT_ART || return 0
B=/usr/share/lonestar/branding

# 1. Wallpaper packages
while read -r p; do safe_remove "$p"; done < <(read_list "$KIT_DIR/packages/remove.list")
# Anything left in Mint background folders (owned by mint-artwork, which the
# meta-package needs) is diverted to the LoneStar wallpaper.
find /usr/share/backgrounds -path '*linuxmint*' -type f \( -iname '*.jpg' -o -iname '*.png' -o -iname '*.webp' \) 2>/dev/null |
  while read -r f; do divert_replace "$f" "$B/lonestar-wallpaper.png"; done
# The "Linux Mint" entries in System Settings -> Backgrounds come from Mint's picture lists
# (XML files). Move them aside so only LoneStar pictures are listed (dpkg-divert keeps a copy
# and survives package updates).
for x in /usr/share/cinnamon-background-properties/*mint*.xml /usr/share/gnome-background-properties/*mint*.xml; do
  [[ -e "$x" ]] || continue
  dpkg-divert --quiet --local --rename --add --divert "${x}.mint-orig" "$x" 2>/dev/null || true
done
ok "Mint wallpapers replaced"

# 2. Logos in icon themes and pixmaps (menu button, System Info, About, etc.)
find /usr/share/icons /usr/share/pixmaps /usr/share/cinnamon -type f \
  \( -iname '*linuxmint*' -o -iname 'mint-logo*' -o -iname 'mintwelcome*' -o -iname '*mint-logo-ring*' \) \
  ! -name '*.mint-orig' 2>/dev/null | while read -r f; do
    case "$f" in
      *.svg) divert_replace "$f" "$B/lonestar-logo.svg" ;;
      *.png) divert_replace "$f" "$B/lonestar-logo-256.png" ;;
    esac
  done
for t in /usr/share/icons/*/; do gtk-update-icon-cache -qf "$t" 2>/dev/null || true; done
ok "Mint logos replaced"

# 3. Welcome screen (Mint-branded) -> disabled; LoneStar first-run wizard replaces it.
if [[ -e /etc/xdg/autostart/mintwelcome.desktop ]]; then
  dpkg-divert --quiet --local --rename --add /etc/xdg/autostart/mintwelcome.desktop 2>/dev/null || true
fi
printf '[Desktop Entry]\nType=Application\nName=mintwelcome\nHidden=true\n' > /etc/xdg/autostart/mintwelcome.desktop
ok "Mint welcome screen disabled"

# 4. Login screen
if [[ -f /etc/lightdm/slick-greeter.conf ]]; then
  dpkg-divert --quiet --local --rename --add /etc/lightdm/slick-greeter.conf 2>/dev/null || true
fi
cat > /etc/lightdm/slick-greeter.conf <<CONF
[Greeter]
background=$B/lonestar-wallpaper.png
draw-user-backgrounds=false
draw-grid=false
logo=$B/lonestar-wordmark.png
theme-name=$THEME_GTK
icon-theme-name=$THEME_ICONS
CONF
ok "Login screen rebranded"

# 5. Boot splash (Plymouth)
if [[ -f /usr/share/plymouth/themes/lonestar/lonestar.plymouth ]]; then
  update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth \
    /usr/share/plymouth/themes/lonestar/lonestar.plymouth 300 >/dev/null
  update-alternatives --set default.plymouth /usr/share/plymouth/themes/lonestar/lonestar.plymouth >/dev/null
  ok "Boot splash set (boot files rebuilt in step 10)"
fi

# 6. GRUB background (menu text is left alone - see BUILD-GUIDE.md section "Branding")
mkdir -p /etc/default/grub.d
cat > /etc/default/grub.d/99_lonestar.cfg <<CONF
GRUB_BACKGROUND="$B/lonestar-grub.png"
GRUB_COLOR_NORMAL="light-gray/black"
GRUB_COLOR_HIGHLIGHT="white/blue"
# Dual boot: list Windows (and other systems) in the boot menu. Ubuntu 24.04 turns this off by default.
GRUB_DISABLE_OS_PROBER=false
GRUB_TIMEOUT_STYLE=menu
GRUB_TIMEOUT=10
CONF
ok "GRUB background set, Windows shown in boot menu (applies on installed systems)"

# 7. Installer slideshow. It must stay installed: Mint's installer drops its admin rights
#    to show the slideshow and, when there is no slideshow, never takes them back. Its
#    final step then quits ("Refusing to initialize GTK+") at "Almost finished copying files".
#    So keep Mint's slideshow package and show LoneStar slides in it.
S=/usr/share/ubiquity-slideshow
if [[ -d /usr/lib/ubiquity ]] && ! dpkg -s ubiquity-slideshow-mint >/dev/null 2>&1; then
  apt_run install -y --no-install-recommends ubiquity-slideshow-mint >/dev/null 2>&1 ||
    warn "ubiquity-slideshow-mint could not be reinstalled - using a LoneStar-only slideshow folder"
fi
mkdir -p "$S/slides"
find "$S" -type f \( -iname '*.png' -o -iname '*.jpg' \) ! -name 'lonestar-*' |
  while read -r f; do divert_replace "$f" "$B/lonestar-wallpaper.png"; done
if [[ -e "$S/slides/index.html" ]]; then
  divert_replace "$S/slides/index.html" /usr/share/lonestar/installer-slides/index.html
else
  cp -f /usr/share/lonestar/installer-slides/index.html "$S/slides/index.html"
fi
cp -f "$B/lonestar-wallpaper.png" "$S/slides/lonestar-wallpaper.png"
if [[ -s "$S/slides/index.html" ]]; then ok "Installer slideshow: LoneStar slides (keeps the installer from crashing)"
else warn "Installer slideshow missing - the installer will crash near the end"; fi

# 8. Live-session installer launcher -> "Install LoneStar *Nix" with LoneStar icon.
#    Found by what it runs (ubiquity on Mint 22.x, live-installer on Mint 27), so it
#    works whatever the launcher is called. Never touches mintinstall (Software Manager).
found=0
for f in $(grep -lE '^Exec=.*(ubiquity|live-installer)' /usr/share/applications/*.desktop 2>/dev/null); do
  grep -q 'mintinstall' "$f" && continue
  sed -i -E "/^Name\[[^]]*\]=/d; /^GenericName\[[^]]*\]=/d" "$f"
  sed -i -E "s|^Name=.*|Name=Install $(printf '%s' "$DISTRO_NAME" | sed 's/[&|\\]/\\&/g')|; s|^Icon=.*|Icon=$B/lonestar-logo.svg|; /^Comment/ s|Linux Mint|LoneStar|g" "$f"
  ok "Installer launcher renamed: $(basename "$f")"; found=1
done
[[ $found -eq 1 ]] || warn "No installer launcher found in /usr/share/applications (live desktop icon keeps Mint's name)"

# 9. Live session user and computer name: mint@mint -> lonestar@lonestar (casper; takes effect via step 10)
if enabled RENAME_LIVE_USER && [[ -f /etc/casper.conf ]]; then
  sed -i -E "s|^(export )?USERNAME=.*|export USERNAME=\"$LIVE_USER\"|; s|^(export )?USERFULLNAME=.*|export USERFULLNAME=\"$DISTRO_NAME live user\"|; s|^(export )?HOST=.*|export HOST=\"$LIVE_HOST\"|" /etc/casper.conf
  ok "Live session user: $LIVE_USER@$LIVE_HOST"
elif enabled RENAME_LIVE_USER; then
  warn "/etc/casper.conf not found - live user name unchanged"
fi

# 9b. No live login screen: the live USB auto-logs in like stock Mint. (1.6.1 changed the
#     live user's ID to show a login screen, which crashed the installer.) Remove any
#     leftovers when this runs again in an older Cubic project.
systemctl disable lonestar-live-login.service >/dev/null 2>&1 || true
rm -f /etc/systemd/system/lonestar-live-login.service /usr/local/sbin/lonestar-live-login \
      /etc/lonestar/live-login.conf /etc/lightdm/lightdm.conf.d/90-lonestar-live-login.conf
info "Live USB: auto-login (no password), as in stock Mint"

# 9c. Every other place the system says "Linux Mint": OS name, System Info, menu entries,
#     autostart, login text (keeps ID=linuxmint and the mint packages so updates work).
if [[ -x /usr/local/sbin/lonestar-rebrand ]]; then /usr/local/sbin/lonestar-rebrand | sed 's/^/    /' >>"$LOG_DIR/rebrand.log" 2>&1; ok "Name 'Linux Mint' replaced everywhere it is shown"; fi

# 10. Rebuild the boot files LAST. The live session reads its user name and computer
#     name from the copy of casper.conf inside the initrd (not the one in the system),
#     and the boot splash lives there too - so this must run after steps 5 and 9.
#     Cubic copies this initrd into the ISO (Options -> Kernel).
if update-initramfs -u -k all >>"$LOG_DIR/initramfs.log" 2>&1; then
  ok "Boot files (initrd) rebuilt"
  if enabled RENAME_LIVE_USER && command -v unmkinitramfs >/dev/null; then
    rd="$(ls -1t /boot/initrd.img-* 2>/dev/null | head -1)"; tmp="$(mktemp -d)"
    unmkinitramfs "$rd" "$tmp" >/dev/null 2>&1
    got="$(cat "$tmp"/main/etc/casper.conf "$tmp"/etc/casper.conf 2>/dev/null | sed -nE 's/^(export )?USERNAME="?([^"]*)"?/\2/p' | head -1)"
    rm -rf "$tmp"
    if [[ "$got" == "$LIVE_USER" ]]; then ok "Live user '$LIVE_USER' confirmed inside $(basename "$rd")"
    else warn "Initrd still has live user '${got:-unknown}' - see BUILD-GUIDE.md 13 (\"still says mint@mint\")"; fi
  fi
else
  warn "update-initramfs failed - live session may still say mint@mint (log: $LOG_DIR/initramfs.log)"
fi
true
