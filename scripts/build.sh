#!/usr/bin/env bash
# Builds every tweak in tweaks/*/ for both package schemes:
#   rootless -> iphoneos-arm64, iOS 15+  (Dopamine, palera1n rootless)
#   rootful  -> iphoneos-arm,   iOS 14+  (palera1n rootful, checkra1n, unc0ver)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ -z "${THEOS:-}" ]]; then
	echo "error: THEOS is not set" >&2
	exit 1
fi

shopt -s nullglob
makefiles=("$ROOT"/tweaks/*/Makefile)
if [[ ${#makefiles[@]} -eq 0 ]]; then
	echo "error: no tweaks found in $ROOT/tweaks" >&2
	exit 1
fi

# Drop stale packages so only this run's debs get published.
for dir in "$ROOT"/tweaks/*/packages; do
	rm -rf "$dir"
done

built=0
for scheme in rootless rootful; do
	# There is no "rootful" module in Theos: rootful is the empty scheme.
	scheme_arg=""
	[[ $scheme == rootless ]] && scheme_arg="rootless"

	for makefile in "$ROOT"/tweaks/*/Makefile; do
		dir="$(dirname "$makefile")"
		echo "=== Building $(basename "$dir") [$scheme]"
		make -C "$dir" clean >/dev/null 2>&1 || true
		make -C "$dir" package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME="$scheme_arg"
		built=$((built + 1))
	done
done

echo "=== Built $built package(s)"
find "$ROOT/tweaks" -name '*.deb' -exec ls -l {} \;
