#!/usr/bin/env bash
# Generates a flat APT repository from .deb files:
#   repo/
#   ├── debs/*.deb
#   ├── Packages
#   ├── Packages.bz2
#   └── Packages.gz
# Usage: make-repo.sh [source-dir-with-debs] [output-dir]
set -euo pipefail

SRC="${1:-debs}"
OUT="${2:-repo}"

for tool in dpkg-scanpackages bzip2 gzip; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		echo "error: $tool not found (on Debian/Ubuntu: apt install dpkg-dev bzip2)" >&2
		exit 1
	fi
done

shopt -s nullglob
debs=("$SRC"/*.deb)
if [[ ${#debs[@]} -eq 0 ]]; then
	echo "error: no .deb files in $SRC" >&2
	exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT/debs"
cp -f "${debs[@]}" "$OUT/debs/"

(
	cd "$OUT"
	dpkg-scanpackages -m debs /dev/null > Packages
	bzip2 -9fk Packages
	gzip -9c Packages > Packages.gz
)

echo "=== APT repository written to $OUT:"
cat "$OUT/Packages"
