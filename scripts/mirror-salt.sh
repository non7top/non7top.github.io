#!/usr/bin/env bash
# Mirrors just enough of Salt's official apt repo (packages.broadcom.com)
# to install salt-minion, while keeping the upstream signed Release/InRelease
# files byte-for-byte untouched (so the existing salt-archive-keyring still
# verifies them, no new GPG key required).
#
# dists/ metadata is copied verbatim (recursively, including by-hash/) since
# apt hashes it against the signed Release file. pool/ is NOT mirrored in
# full - only the .deb for the current latest version of each package in
# $PACKAGES is fetched, since apt always resolves to the newest version
# and never requests older pool entries.
set -euo pipefail

BASE_URL="${BASE_URL:-https://packages.broadcom.com/artifactory/saltproject-deb}"
DIST="${DIST:-stable}"
ARCH="${ARCH:-amd64}"
PACKAGES=(salt-minion salt-common)

OUT_DIR="${1:?usage: mirror-salt.sh <output-dir>}"
mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"

DISTS_DIR="$OUT_DIR/dists/$DIST"
POOL_DIR="$OUT_DIR/pool"
mkdir -p "$DISTS_DIR" "$POOL_DIR"

echo "==> Fetching top-level Release files (verbatim)"
for f in InRelease Release Release.gpg; do
    curl -fsSL "$BASE_URL/dists/$DIST/$f" -o "$DISTS_DIR/$f"
done

echo "==> Mirroring dists/$DIST/main/binary-$ARCH verbatim (including by-hash/)"
wget -q -r -np -nH --cut-dirs=4 -R "index.html*" \
    -P "$DISTS_DIR" \
    "$BASE_URL/dists/$DIST/main/binary-$ARCH/"
# wget saves the by-hash directory listing pages too; drop any stray index files.
find "$DISTS_DIR/main/binary-$ARCH" -name "index.html*" -delete

PACKAGES_FILE="$DISTS_DIR/main/binary-$ARCH/Packages"
[ -f "$PACKAGES_FILE" ] || { echo "Packages file missing after mirror" >&2; exit 1; }

echo "==> Resolving latest version + Filename for: ${PACKAGES[*]}"
VERSIONS_FILE="$OUT_DIR/MIRRORED_VERSIONS"
: > "$VERSIONS_FILE"

for pkg in "${PACKAGES[@]}"; do
    best_version=""
    best_filename=""
    while IFS= read -r -d '' block; do
        name=$(printf '%s' "$block" | sed -n 's/^Package: //p' | head -1)
        [ "$name" = "$pkg" ] || continue
        version=$(printf '%s' "$block" | sed -n 's/^Version: //p' | head -1)
        filename=$(printf '%s' "$block" | sed -n 's/^Filename: //p' | head -1)
        [ -n "$version" ] || continue
        if [ -z "$best_version" ] || dpkg --compare-versions "$version" gt "$best_version"; then
            best_version="$version"
            best_filename="$filename"
        fi
    done < <(awk -v RS='\n\n' '{printf "%s\0", $0}' "$PACKAGES_FILE")

    if [ -z "$best_version" ]; then
        echo "Package $pkg not found in $PACKAGES_FILE" >&2
        exit 1
    fi

    echo "==> Latest $pkg: $best_version ($best_filename)"
    echo "$pkg=$best_version" >> "$VERSIONS_FILE"

    dest="$OUT_DIR/$best_filename"
    mkdir -p "$(dirname "$dest")"
    curl -fsSL "$BASE_URL/$best_filename" -o "$dest"
done

sort -o "$VERSIONS_FILE" "$VERSIONS_FILE"
echo "==> Done. Staged tree at $OUT_DIR:"
find "$OUT_DIR" -type f | sort
