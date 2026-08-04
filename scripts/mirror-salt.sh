#!/usr/bin/env bash
# Mirrors just enough of Salt's official apt repo (packages.broadcom.com)
# to install salt-minion, while keeping the upstream signed Release/InRelease
# files byte-for-byte untouched (so the existing salt-archive-keyring still
# verifies them, no new GPG key required).
#
# dists/ metadata is copied verbatim (recursively, including by-hash/) since
# apt hashes it against the signed Release file. pool/ is NOT mirrored in
# full - only the .deb for the current latest version of $ROOT_PACKAGES and
# their transitive same-repo dependencies (resolve_salt_deps.py walks the
# Depends/Pre-Depends graph, stopping at names not present in this repo,
# e.g. dctrl-tools/debconf which come from the OS archive instead). This
# way a future salt-minion release that grows a new same-repo dependency
# gets mirrored automatically instead of 404ing at install time.
set -euo pipefail

BASE_URL="${BASE_URL:-https://packages.broadcom.com/artifactory/saltproject-deb}"
DIST="${DIST:-stable}"
ARCH="${ARCH:-amd64}"
ROOT_PACKAGES=(salt-minion)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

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

echo "==> Resolving dependency closure for: ${ROOT_PACKAGES[*]}"
RESOLVED=$(python3 "$SCRIPT_DIR/resolve_salt_deps.py" "$PACKAGES_FILE" "$(IFS=,; echo "${ROOT_PACKAGES[*]}")")

VERSIONS_FILE="$OUT_DIR/MIRRORED_VERSIONS"
: > "$VERSIONS_FILE"

while IFS='=' read -r pkg version filename; do
    [ -n "$pkg" ] || continue
    echo "==> Mirroring $pkg: $version ($filename)"
    echo "$pkg=$version" >> "$VERSIONS_FILE"

    dest="$OUT_DIR/$filename"
    mkdir -p "$(dirname "$dest")"
    curl -fsSL "$BASE_URL/$filename" -o "$dest"
done <<< "$RESOLVED"

sort -o "$VERSIONS_FILE" "$VERSIONS_FILE"
echo "==> Done. Staged tree at $OUT_DIR:"
find "$OUT_DIR" -type f | sort
