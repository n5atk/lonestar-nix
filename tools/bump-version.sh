#!/bin/bash
# Release helper: bump-version.sh X.Y.Z
# Sets DISTRO_VERSION in lonestar.conf and updates every version marked "<!-- ver -->" in
# BUILD-GUIDE.md. Then add a "## New in X.Y.Z" section at the top of README.md (the tests
# fail until you do), and describe new features in the BUILD-GUIDE with "(X.Y.Z)" in the heading.
set -eu
cd "$(dirname "$0")/.."
new="${1:?usage: tools/bump-version.sh X.Y.Z}"
[[ "$new" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Version must look like 1.6.8"; exit 1; }
old="$(sed -nE 's/^DISTRO_VERSION="([^"]+)".*/\1/p' lonestar.conf)"
[[ "$old" != "$new" ]] || { echo "Already $new"; exit 0; }
sed -i "s/^DISTRO_VERSION=\"$old\"/DISTRO_VERSION=\"$new\"/" lonestar.conf
sed -i "/<!-- ver -->/ s/$(sed 's/\./\\./g' <<<"$old")/$new/g" BUILD-GUIDE.md
echo "Version $old -> $new (lonestar.conf and BUILD-GUIDE.md)."
echo "Next: add a \"## New in $new\" section at the top of README.md."
