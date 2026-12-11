#!/bin/bash
# lonestar-source-build.sh - build LoneStar *Nix's Mint-derived packages from source.
#
#   tools/lonestar-source-build.sh all            run every stage, one after the other
#   tools/lonestar-source-build.sh sources rebrand build   run only some stages
#   tools/lonestar-source-build.sh --dry-run all  show what it would do, change nothing
#
# Stages (each can be re-run; finished work is remembered, so a stopped run resumes):
#   host     install the build tools on this computer          (needs sudo)
#   chroot   make a clean Ubuntu 24.04 build chroot             (no root needed)
#   sources  download Mint's source packages and Ubuntu's own
#   rebrand  change "Linux Mint" to LoneStar *Nix IN THE SOURCE, add a +lonestar version
#   build    compile every package in the clean chroot, in dependency order
#   repo     make your own signed apt repository from the results
#   iso-prep print how to point the ISO build (Cubic) at that repository
#
# Options: --work DIR   --jobs N (cores to compile with, default: all)   --only PKG   --force (redo finished work)   --insecure (no signature
#          check on Mint's source, only if its keyring is not installed)   --dry-run
# Settings (environment): SUITE=noble MINT_SUITE=zena SUFFIX=+lonestar PKGLIST=file
#          MINT_URL UBUNTU_URL MINT_KEYRING UBUNTU_KEYRING DEBEMAIL
#
# Run it on Linux Mint or Ubuntu 24.04 with ~100 GB free and time to spare; do it in a
# VirtualBox VM if you do not want it on your everyday system.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="${WORK:-$HOME/lonestar-src}"
SUITE="${SUITE:-noble}"
MINT_SUITE="${MINT_SUITE:-zena}"
MINT_URL="${MINT_URL:-http://packages.linuxmint.com}"
UBUNTU_URL="${UBUNTU_URL:-http://archive.ubuntu.com/ubuntu}"
# Mint's package-signing key lives under different names on different Mint releases, so
# look in the usual places (and in the apt source lists) unless MINT_KEYRING is given.
find_mint_keyring() {
  local f d
  for f in /usr/share/keyrings/mint-archive-keyring.gpg /usr/share/keyrings/linuxmint-archive-keyring.gpg \
           /usr/share/keyrings/linuxmint-keyring.gpg /usr/share/keyrings/mint-keyring.gpg; do
    [[ -r "$f" ]] && { echo "$f"; return 0; }
  done
  # a path named by a Mint source line:  signed-by=/path/to/key.gpg
  f="$(grep -rhs -i 'linuxmint' /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null | grep -oE 'signed-by=[^] ]+' | head -1 | cut -d= -f2)"
  [[ -n "$f" && -r "$f" ]] && { echo "$f"; return 0; }
  for d in /usr/share/keyrings /etc/apt/trusted.gpg.d /etc/apt/keyrings; do
    f="$(ls -1 "$d"/*mint*.gpg "$d"/*mint*.asc 2>/dev/null | head -1)"
    [[ -n "$f" && -r "$f" ]] && { echo "$f"; return 0; }
  done
  echo /usr/share/keyrings/mint-archive-keyring.gpg
}
MINT_KEYRING_USER="${MINT_KEYRING:-}"
MINT_KEYRING="${MINT_KEYRING:-$(find_mint_keyring)}"
UBUNTU_KEYRING="${UBUNTU_KEYRING:-/usr/share/keyrings/ubuntu-archive-keyring.gpg}"
SUFFIX="${SUFFIX:-+lonestar}"
RUNTESTS="${RUNTESTS:-0}"   # 1 = also run each package's own test suite (a test can fail in a chroot though the build is fine)
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 2)}"   # compile with this many cores at once
PKGLIST="${PKGLIST:-$HERE/source-build/packages.list}"
EXTRA_DEPS_FILE="${EXTRA_DEPS_FILE:-$HERE/source-build/extra-build-deps.list}"
NAME="LoneStar *Nix"
export DEBFULLNAME="${DEBFULLNAME:-LoneStar Nix builder}"
export DEBEMAIL="${DEBEMAIL:-builder@lonestar.invalid}"
DRY=0; FORCE=0; INSECURE=0; ONLY=""; STAGES=()

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }
run()  { if ((DRY)); then printf '  + %s\n' "$*"; else "$@"; fi; }
esc()  { printf '%s' "$1" | sed 's/[\\&|]/\\&/g'; }

main_args() {
while (($#)); do
  case "$1" in
    --dry-run) DRY=1 ;;
    --force) FORCE=1 ;;
    --insecure) INSECURE=1 ;;
    --work) WORK="${2:?--work needs a folder}"; shift ;;
    --only) ONLY="${2:?--only needs a package name}"; shift ;;
    --run-tests) RUNTESTS=1 ;;
    --jobs) JOBS="${2:?--jobs needs a number}"; shift ;;
    -h|--help) sed -n 2,26p "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    host|chroot|sources|rebrand|build|repo|iso-prep) STAGES+=("$1") ;;
    all) STAGES=(host chroot sources rebrand build repo iso-prep) ;;
    *) die "Unknown option or stage: $1  (see --help)" ;;
  esac
  shift
done
((${#STAGES[@]})) || die "Say what to run, for example:  $0 all   (or --help)"
}
S="$WORK/state"
done_p() { ((FORCE)) && return 1; [[ -e "$S/$1" ]]; }
mark()   { ((DRY)) || printf '%s\n' "${2:-}" > "$S/$1"; }
# same_p NAME VALUE: this step was already done for exactly this source version
same_p() { ((FORCE)) && return 1; [[ -n "$2" && "$(cat "$S/$1" 2>/dev/null)" == "$2" ]]; }

packages() {  # the package list, one name per line
  grep -vE '^[[:space:]]*(#|$)' "$PKGLIST" | sed -E 's/[[:space:]]+#.*$//; s/[[:space:]]+$//' |
    { if [[ -n "$ONLY" ]]; then grep -Fx -- "$ONLY"; else cat; fi; }
}

# ------------------------------------------------------------------ rebranding the source
# Edits the unpacked source of ONE package. Text only; nothing here needs the network.
#  1. python lines   distribution = "Linux Mint"      -> LoneStar *Nix   (System Reports)
#  2. launchers      Name/GenericName/Comment/Keywords lines in *.desktop(.in)
#  3. every other "Linux Mint" is LISTED in the report so you can review it; it is not
#     changed automatically, because some are checks the program needs.
#  4. a patch you wrote, $WORK/patches/<package>.patch, is applied last (patch -p1).
rebrand_tree() {  # rebrand_tree DIR PKG
  local d="$1" pkg="$2" f n=0 rep="$WORK/report/$2.txt"
  while IFS= read -r -d '' f; do
    sed -i -E "s/^([[:space:]]*distribution = )\"Linux Mint\"[[:space:]]*$/\\1\"$(esc "$NAME")\"/" "$f"; n=$((n+1))
  done < <(find "$d" -name '*.py' -type f -not -path '*/debian/*' -print0 2>/dev/null)
  while IFS= read -r -d '' f; do
    grep -qiE '^(Name|GenericName|Comment|Keywords)(\[[^]]*\])?=.*linux ?mint' "$f" || continue
    sed -i -E "/^(Name|GenericName|Comment|Keywords)(\[[^]]*\])?=/ s/Linux ?Mint/$(esc "$NAME")/gI" "$f"; n=$((n+1))
  done < <(find "$d" \( -name '*.desktop' -o -name '*.desktop.in' -o -name '*.desktop.in.in' \) -type f -print0 2>/dev/null)
  if [[ -f "$WORK/patches/$pkg.patch" ]]; then
    (cd "$d" && patch -p1 --no-backup-if-mismatch < "$WORK/patches/$pkg.patch" >/dev/null) && n=$((n+1)) || warn "$pkg: your patch did not apply cleanly"
  fi
  grep -rIn -iE 'linux ?mint' "$d" --exclude-dir=po --exclude-dir=.git --exclude-dir=debian \
       --exclude='*.po' --exclude='*.pot' --exclude='ChangeLog*' --exclude='COPYING*' 2>/dev/null |
       sed "s#^$d/##" > "$rep"
  echo "$n"
}

# ------------------------------------------------------------------ stages
preflight() {  # things that make a build fail late; checked before the long stages
  ((DRY)) && return 0
  local f=/proc/sys/kernel/apparmor_restrict_unprivileged_userns free_gb mem_gb
  if [[ -r $f && "$(cat $f)" == 1 ]]; then
    say "Ubuntu 24.04 blocks the unprivileged build chroot; allowing it until the next reboot (sudo)"
    sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0 >/dev/null || warn "Could not change it; the chroot stage may fail with 'Operation not permitted'"
  fi
  free_gb=$(df -P --output=avail -BG "$WORK" 2>/dev/null | tail -1 | tr -dc 0-9)
  [[ -n "$free_gb" && "$free_gb" -lt 60 ]] && warn "Only ${free_gb} GB free in $WORK; a full build wants about 100 GB"
  mem_gb=$(awk '/MemTotal/ {printf "%d", $2/1048576}' /proc/meminfo 2>/dev/null)
  [[ -n "$mem_gb" && "$mem_gb" -lt 6 ]] && warn "Only ${mem_gb} GB of RAM; big packages (muffin, cinnamon) may need 8 GB or more"
  local v; v="$(systemd-detect-virt 2>/dev/null)"; [[ -n "$v" && "$v" != none ]] && say "Running inside a virtual machine ($v) - that works fine for this build"
  return 0
}

st_host() {
  say "Installing build tools (sudo)"
  run sudo apt-get install -y sbuild mmdebstrap uidmap devscripts dpkg-dev quilt reprepro gnupg \
      debian-archive-keyring ubuntu-keyring patch curl
  preflight
  mark host
}

st_chroot() {
  local tar="$WORK/$SUITE.tar.zst"
  preflight
  if [[ -e "$tar" ]] && ! ((FORCE)); then say "Build chroot already exists ($tar)"; return 0; fi
  say "Making a clean $SUITE build chroot (several minutes)"
  run mmdebstrap --mode=unshare --variant=buildd --components="main universe" --include=ca-certificates \
      "$SUITE" "$tar" \
      "deb $UBUNTU_URL $SUITE main universe" \
      "deb $UBUNTU_URL $SUITE-updates main universe" \
      "deb $UBUNTU_URL $SUITE-security main universe" || die "Could not make the chroot (is uidmap installed? run the 'host' stage)"
}

# Mint spreads its signing keys over several files (and rotates them), so the single file
# find_mint_keyring picks may lack the key the repository is signed with now. This gathers
# every Mint key on the computer into ONE keyring in the work folder.
mint_key_files() {
  local d f dirs="${MINT_KEY_DIRS:-/usr/share/keyrings /etc/apt/trusted.gpg.d /etc/apt/keyrings}"
  for d in $dirs; do
    for f in "$d"/*mint*; do
      [[ -f "$f" && "$f" != *~ && "$f" != *.save && "$f" != *.old && "$f" != *.dpkg-* ]] && echo "$f"
    done
  done
  grep -rhs -i 'linuxmint' /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null | grep -oE 'signed-by=[^] ]+' | cut -d= -f2 |
    while read -r f; do [[ -f "$f" ]] && echo "$f"; done
}
combine_mint_keys() {
  local out="$WORK/mint-keyring.gpg" tmp f n=0
  command -v gpg >/dev/null 2>&1 || return 1
  tmp="$(mktemp -d)"
  while IFS= read -r f; do GNUPGHOME="$tmp" gpg --batch --quiet --import "$f" 2>/dev/null && n=$((n+1)); done < <(mint_key_files | sort -u)
  ((n)) && GNUPGHOME="$tmp" gpg --batch --export > "$out" 2>/dev/null
  rm -rf "$tmp"; [[ -s "$out" ]]
}
use_mint_keyring() {  # unless the user named a keyring, use the combined one
  [[ -n "$MINT_KEYRING_USER" ]] && return 0
  if [[ ! -s "$WORK/mint-keyring.gpg" ]] || ((FORCE)); then ((DRY)) && return 0; combine_mint_keys || return 0; fi
  [[ -s "$WORK/mint-keyring.gpg" ]] && MINT_KEYRING="$WORK/mint-keyring.gpg"
  return 0
}

apt_opts() {  # private apt state under $WORK/apt, so the real system is never touched
  local a="$WORK/apt"
  APT=(-o Dir::Etc::sourcelist="$a/sources.list" -o Dir::Etc::sourceparts=/dev/null
       -o Dir::Etc::preferences="$a/preferences" -o Dir::Etc::preferencesparts=/dev/null
       -o Dir::State="$a/state" -o Dir::Cache="$a/cache" -o Debug::NoLocking=1 -o APT::Sandbox::User=)
}

st_sources() {
  local a="$WORK/apt" mk ub pkg got=0 miss=() before after picked
  use_mint_keyring
  mkdir -p "$a/state/lists/partial" "$a/cache/archives/partial"
  if ((INSECURE)); then mk="[trusted=yes]"; else
    [[ -r "$MINT_KEYRING" ]] || { ((DRY)) && warn "(dry run) Mint's keyring is not here; a real run would stop" || die "Mint's keyring ($MINT_KEYRING) was not found. Find it with:  ls /usr/share/keyrings /etc/apt/trusted.gpg.d | grep -i mint   then run again with  MINT_KEYRING=/that/file  (or use --insecure, which skips the signature check)."; }
    mk="[signed-by=$MINT_KEYRING]"
  fi
  ub="[signed-by=$UBUNTU_KEYRING]"; [[ -r "$UBUNTU_KEYRING" ]] || ub="[trusted=yes]"
  if ! ((DRY)); then
    cat > "$a/sources.list" <<L
deb-src $mk $MINT_URL $MINT_SUITE main upstream import backport
deb-src $ub $UBUNTU_URL $SUITE main universe
deb-src $ub $UBUNTU_URL $SUITE-updates main universe
L
    # apt-get source also accepts a BINARY name (mint-info-cinnamon -> source "mint-info");
    # the real source name is remembered in state/srcname.<listed name>
    # Mint's package wins when both Mint and Ubuntu have one
    cat > "$a/preferences" <<L
Package: *
Pin: origin $(sed -E 's#https?://([^/]+).*#\1#' <<<"$MINT_URL")
Pin-Priority: 700
L
  fi
  apt_opts
  say "Reading the source lists"
  if ((DRY)); then run apt-get "${APT[@]}" update; else
    apt-get "${APT[@]}" update >"$WORK/logs/apt-update.log" 2>&1 || {
      tail -n 6 "$WORK/logs/apt-update.log" >&2
      if grep -q NO_PUBKEY "$WORK/logs/apt-update.log"; then
        die "Mint's signing key $(grep -oE 'NO_PUBKEY [0-9A-F]+' "$WORK/logs/apt-update.log" | head -1 | cut -d' ' -f2) is not on this computer. Try:  sudo apt update && sudo apt install --reinstall linuxmint-keyring  then run again; or use --insecure to skip the signature check."
      fi
      die "apt-get update failed - see $WORK/logs/apt-update.log"; }
  fi
  say "Downloading source packages into $WORK/src"
  while read -r pkg; do
    if ((DRY)); then printf '  + apt-get source --download-only %s\n' "$pkg"; continue; fi
    before="$(basename "$(newest_dsc "$pkg")" 2>/dev/null)"
    if (cd "$WORK/src" && apt-get "${APT[@]}" source --download-only "$pkg" >"$WORK/logs/src-$pkg.log" 2>&1); then
      picked="$(sed -nE "s/^Picking '([^']+)' as source package instead of.*/\1/p" "$WORK/logs/src-$pkg.log" | head -1)"
      printf '%s\n' "${picked:-$pkg}" > "$S/srcname.$pkg"
      got=$((got+1)); after="$(basename "$(newest_dsc "$pkg")")"
      [[ -n "$picked" ]] && echo "   note $pkg is built from source package $picked"
      if [[ -z "$before" ]]; then echo "   got  $pkg ($after)"
      elif [[ "$before" != "$after" ]]; then echo "   NEW  $pkg: Mint published a newer version ($before -> $after); it will be rebranded and rebuilt"
      else echo "   same $pkg"; fi
    else miss+=("$pkg"); echo "   skip $pkg (not published, see logs/src-$pkg.log)"; fi
  done < <(packages)
  say "$got source package(s) downloaded${miss[*]:+; not found: ${miss[*]}}"
}

# The list may name a BINARY package; apt then downloads the source package that builds it
# (mint-info-cinnamon -> mint-info). state/srcname.<listed name> remembers the real name.
srcname() { local n; n="$(cat "$S/srcname.$1" 2>/dev/null)"; echo "${n:-$1}"; }
newest_dsc() { local n; n="$(srcname "$1")"; ls -1v "$WORK"/src/"$n"_*.dsc 2>/dev/null | grep -v '+lonestar' | tail -1; }
rebranded_dsc() { local n; n="$(srcname "$1")"; ls -1v "$WORK"/dsc/"$n"_*+lonestar*.dsc 2>/dev/null | tail -1; }

st_rebrand() {
  local pkg dsc t dir n total=0 base up
  while read -r pkg; do
    dsc="$(newest_dsc "$pkg")"; [[ -n "$dsc" ]] || { ((DRY)) && echo "  + rebrand $pkg"; continue; }
    same_p "rb.$pkg" "$(basename "$dsc")" && continue
    if ((DRY)); then echo "  + rebrand $pkg ($dsc)"; continue; fi
    t="$WORK/tree/$pkg"; rm -rf "$t"; mkdir -p "$t"
    # dpkg-source -b looks for the ORIGINAL tarball of this exact upstream version next to the tree
    base="$(basename "$dsc" .dsc)"; up="${base#*_}"; up="${up%-*}"
    ln -sf "$WORK"/src/"$(srcname "$pkg")_${up}".orig*.tar.* "$t"/ 2>/dev/null
    (cd "$t" && dpkg-source -x "$dsc" src >/dev/null 2>&1) || { warn "$pkg: could not unpack $dsc"; continue; }
    dir="$t/src"
    n="$(rebrand_tree "$dir" "$pkg")"
    (cd "$dir" && dch --local "$SUFFIX" --distribution "$SUITE" --force-distribution \
        "Rebuilt from source for $NAME. Branding changed; see LoneStar notes." >/dev/null 2>&1) || warn "$pkg: could not add the $SUFFIX version"
    (cd "$t" && dpkg-source --auto-commit -b src >"$WORK/logs/pack-$pkg.log" 2>&1) || { warn "$pkg: could not repack (see logs/pack-$pkg.log)"; continue; }
    mv -f "$t"/*.dsc "$t"/*.tar.* "$WORK/dsc/" 2>/dev/null
    rm -f "$S/b.$pkg"; mark "rb.$pkg" "$(basename "$dsc")"; total=$((total+1))
    echo "   $pkg: $n edit(s), $(wc -l < "$WORK/report/$pkg.txt") other mention(s) left to review"
  done < <(packages)
  say "Rebranded $total package(s). Review the leftovers in $WORK/report/ (one file per package)."
}

# build dependencies missing from a package's own list (see extra-build-deps.list)
extra_deps() {  # extra_deps PKG -> words
  [[ -r "$EXTRA_DEPS_FILE" ]] || return 0
  awk -F: -v p="$1" -v sn="$(srcname "$1")" '/^[[:space:]]*#/ || NF<2 {next}
    { n=$1; gsub(/[[:space:]]/,"",n); if (n=="*" || n==p || n==sn) print $2 }' "$EXTRA_DEPS_FILE"
}

build_one() {  # build_one PKG -> 0 on success
  local pkg="$1" dsc debs=() a=() f
  dsc="$(rebranded_dsc "$pkg")"
  if ((DRY)); then echo "  + sbuild --chroot-mode=unshare --chroot $WORK/$SUITE.tar.zst ${dsc:-<$pkg, rebranded>}"; return 0; fi
  [[ -n "$dsc" ]] || { echo "   no rebranded source for $pkg"; return 2; }
  while IFS= read -r f; do debs+=("--extra-package=$f"); done < <(find "$WORK/out" -name '*.deb' 2>/dev/null)
  a=(--chroot-mode=unshare --chroot "$WORK/$SUITE.tar.zst" -d "$SUITE" --arch-all
     --no-run-lintian --build-dir "$WORK/out/$pkg" "--debbuildopts=-j$JOBS"
     "--extra-repository=deb $MINT_URL $MINT_SUITE main upstream import backport")
  ((RUNTESTS)) || a+=(--profiles=nocheck)
  [[ -r "$MINT_KEYRING" ]] && a+=("--extra-repository-key=$MINT_KEYRING")
  local d; for d in $(extra_deps "$pkg"); do a+=("--add-depends=$d"); done
  mkdir -p "$WORK/out/$pkg"
  if sbuild "${a[@]}" "${debs[@]}" "$dsc" >"$WORK/logs/build-$pkg.log" 2>&1; then return 0; fi
  # sbuild keeps the detailed log in a separate .build file; put its end in our log so the
  # real reason (missing dependency, compile error) is where you look first
  local bl; bl="$(ls -t "$WORK/out/$pkg"/*.build "$WORK/out/$pkg"/*.log "$HOME"/logs/"$(srcname "$pkg")"_*.build 2>/dev/null | head -1)"
  if [[ -n "$bl" ]]; then { echo; echo "----- end of sbuild's own log ($bl) -----"; tail -n 80 "$bl"; } >> "$WORK/logs/build-$pkg.log"; fi
  return 1
}

st_build() {
  local pkg ok=0 bad=() pass
  preflight; use_mint_keyring
  [[ -e "$WORK/$SUITE.tar.zst" || $DRY -eq 1 ]] || die "No build chroot yet - run the 'chroot' stage first"
  for pass in 1 2; do
    while read -r pkg; do
      same_p "b.$pkg" "$(basename "$(rebranded_dsc "$pkg")")" && continue
      [[ -e "$S/bad.$pkg" && $pass -eq 1 ]] && ((FORCE==0)) && continue
      if build_one "$pkg"; then mark "b.$pkg" "$(basename "$(rebranded_dsc "$pkg")")"; rm -f "$S/bad.$pkg"; ((DRY)) || echo "   built $pkg"; ok=$((ok+1))
      else (( DRY )) || : > "$S/bad.$pkg"; echo "   FAILED $pkg (log: $WORK/logs/build-$pkg.log)"; fi
    done < <(packages)
    # second pass retries failures: a library built later may be what they were missing
    ((pass==1 && DRY==0)) && say "Retrying anything that failed"
  done
  while read -r pkg; do [[ -e "$S/bad.$pkg" ]] && bad+=("$pkg"); done < <(packages)
  ((DRY)) && { say "(dry run) nothing was built"; return 0; }
  say "Built $ok package(s) this run${bad[*]:+; STILL FAILING: ${bad[*]}}"
  ((${#bad[@]})) && warn "Look at the end of each log in $WORK/logs/ - usually a missing build dependency."
  return 0
}

st_repo() {
  local R="$WORK/repo" G="$WORK/gnupg" key f n=0
  export GNUPGHOME="$G"; mkdir -p "$G" "$R/conf"; chmod 700 "$G"
  if ((DRY)); then echo "  + make a signing key, a reprepro repository in $R, and add every .deb and .dsc"; return 0; fi
  key="$(gpg --list-secret-keys --with-colons 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}')"
  if [[ -z "$key" ]]; then
    say "Making the repository's signing key (no password; it only lives in $G)"
    gpg --batch --pinentry-mode loopback --passphrase '' --quick-generate-key "LoneStar Nix packages <$DEBEMAIL>" ed25519 sign never >/dev/null 2>&1 || die "Could not make a signing key"
    key="$(gpg --list-secret-keys --with-colons | awk -F: '$1=="fpr"{print $10; exit}')"
  fi
  cat > "$R/conf/distributions" <<L
Origin: LoneStar
Label: $NAME
Codename: $SUITE
Architectures: amd64 source
Components: main
Description: $NAME packages built from source
SignWith: $key
L
  while IFS= read -r f; do
    reprepro -b "$R" includedeb "$SUITE" "$f" >>"$WORK/logs/repo.log" 2>&1 && n=$((n+1))
  done < <(find "$WORK/out" -name '*.deb' 2>/dev/null)
  while IFS= read -r f; do reprepro -b "$R" -S misc -P optional includedsc "$SUITE" "$f" >>"$WORK/logs/repo.log" 2>&1; done < <(ls "$WORK"/dsc/*.dsc 2>/dev/null)
  gpg --export "$key" > "$R/lonestar-archive-keyring.gpg"
  say "Repository ready: $n package file(s) in $R"
}

st_iso_prep() {
  local R="$WORK/repo"
  cat <<T

Your repository is in:  $R
To build the ISO from it, run these in two terminals on this computer:

  1) serve the repository
       cd "$R" && python3 -m http.server 8080

  2) in Cubic's terminal (it shares this computer's network), from the kit folder:
       LOCAL_REPO_URL=http://127.0.0.1:8080 bash lonestar-setup.sh

The build adds the repository and trusts its key. For each package apt takes the HIGHER
version: yours (Mint's version with $SUFFIX added) when Mint has not changed it, Mint's own when Mint
has published something newer since your build. So Mint's updates, for example the ones
around Christmas, always come through; run this script again ("all") before you build the
ISO and anything Mint updated is rebranded and rebuilt first. Until then,
lonestar-rebrand (and its apt hook) keeps the visible name right.

Keep the source: the .dsc files in $R are the source code you owe to anyone you give the
ISO to (see SOURCE-OFFER.txt).
T
}

main() {
  main_args "$@"
  S="$WORK/state"; mkdir -p "$S" "$WORK"/{src,tree,dsc,out,logs,report,patches}
  for st in "${STAGES[@]}"; do
    case "$st" in
      host) st_host ;; chroot) st_chroot ;; sources) st_sources ;; rebrand) st_rebrand ;;
      build) st_build ;; repo) st_repo ;; iso-prep) st_iso_prep ;;
    esac
  done
  say "Done. Work folder: $WORK"
}
# runs only when executed, not when a test loads the functions with "source"
[[ "${BASH_SOURCE[0]}" == "$0" ]] && main "$@"
