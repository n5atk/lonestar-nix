# Wine + winetricks, plus Wine Mono and Wine Gecko matched to THIS Wine version,
# installed system-wide so new Wine prefixes never prompt to download them.
#
# VARA HF/FM and Winlink Express are installed per user afterwards
# (lonestar-vara-setup, lonestar-winlink-setup). VARA is proprietary and
# Microsoft .NET can't be redistributed, so neither is baked into the ISO.
enabled INSTALL_WINE_VARA || return 0
apt_install_list "$KIT_DIR/packages/wine.list"
command -v wine >/dev/null || { warn "Wine not installed - skipping Mono/Gecko"; return 0; }

WINE_VER="$(wine --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+' | head -1)"
ok "Wine $WINE_VER installed"
WINEHQ=https://dl.winehq.org/wine

url_ok() { curl -fsIL --connect-timeout 15 "$1" >/dev/null 2>&1; }

# Version strings compiled into Wine's appwiz.cpl (the component that installs
# Mono/Gecko). Gecko versions are 2.47.x; anything else is a Mono candidate.
appwiz_versions() {
  local f
  for f in $(find /usr/lib /usr/lib32 /opt -name appwiz.cpl 2>/dev/null); do
    { strings -a "$f"; strings -a -el "$f"; } 2>/dev/null
  done | grep -oxE '[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{1,2}' | sort -uV
}

# Known pairings from Wine release notes, used when detection finds nothing.
mono_for_wine() {
  case "$1" in
    7.0) echo 7.0.0 ;; 8.0) echo 7.4.0 ;; 9.0) echo 8.1.0 ;; 10.0) echo 9.4.0 ;;
  esac
}

# ---- Wine Mono -------------------------------------------------------------
if [[ "${WINE_MONO_VERSION:-auto}" != "no" ]]; then
  candidates=()
  [[ "${WINE_MONO_VERSION:-auto}" != auto ]] && candidates+=("$WINE_MONO_VERSION")
  while read -r v; do [[ "$v" == 2.47.* ]] || candidates+=("$v"); done < <(appwiz_versions | sort -rV)
  t="$(mono_for_wine "$WINE_VER")"; [[ -n "$t" ]] && candidates+=("$t")

  MONO=""
  for v in "${candidates[@]}"; do
    url_ok "$WINEHQ/wine-mono/$v/wine-mono-$v-x86.tar.xz" && { MONO="$v"; break; }
  done
  if [[ -z "$MONO" ]]; then
    warn "Could not work out the Wine Mono version for Wine $WINE_VER - set WINE_MONO_VERSION in lonestar.conf"
  elif [[ -d "/usr/share/wine/mono/wine-mono-$MONO" ]]; then
    ok "Wine Mono $MONO already installed"
  else
    info "Installing Wine Mono $MONO for Wine $WINE_VER (system-wide)"
    mkdir -p /usr/share/wine/mono
    if fetch "$WINEHQ/wine-mono/$MONO/wine-mono-$MONO-x86.tar.xz" /tmp/wine-mono.tar.xz >>"$LOG_DIR/wine.log" 2>&1 \
       && tar -xJf /tmp/wine-mono.tar.xz -C /usr/share/wine/mono; then
      ok "Wine Mono $MONO installed in /usr/share/wine/mono"
    else
      warn "Wine Mono download failed - Wine will offer to download it on first use"
    fi
    rm -f /tmp/wine-mono.tar.xz
  fi
fi

# ---- Wine Gecko (HTML engine: Winlink Express help/forms, installers) ---------
if enabled INSTALL_WINE_GECKO; then
  GECKO=""
  for v in $(appwiz_versions | grep '^2\.47\.' | sort -rV) 2.47.4 2.47.3 2.47.2; do
    url_ok "$WINEHQ/wine-gecko/$v/wine-gecko-$v-x86.tar.xz" && { GECKO="$v"; break; }
  done
  if [[ -n "$GECKO" && ! -d "/usr/share/wine/gecko/wine-gecko-$GECKO-x86" ]]; then
    mkdir -p /usr/share/wine/gecko
    for arch in x86 x86_64; do
      fetch "$WINEHQ/wine-gecko/$GECKO/wine-gecko-$GECKO-$arch.tar.xz" "/tmp/gecko-$arch.tar.xz" >>"$LOG_DIR/wine.log" 2>&1 \
        && tar -xJf "/tmp/gecko-$arch.tar.xz" -C /usr/share/wine/gecko && rm -f "/tmp/gecko-$arch.tar.xz"
    done
    [[ -d "/usr/share/wine/gecko/wine-gecko-$GECKO-x86" ]] && ok "Wine Gecko $GECKO installed" || warn "Wine Gecko download failed"
  elif [[ -n "$GECKO" ]]; then
    ok "Wine Gecko $GECKO already installed"
  else
    warn "Could not find a Wine Gecko build for Wine $WINE_VER"
  fi
fi

# Record what was installed for the user-side helpers and the guide.
mkdir -p /etc/lonestar
printf 'WINE_VERSION="%s"\nWINE_MONO="%s"\nWINE_GECKO="%s"\n' "$WINE_VER" "${MONO:-}" "${GECKO:-}" > /etc/lonestar/wine.conf
true
