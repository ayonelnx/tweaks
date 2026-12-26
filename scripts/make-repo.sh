#!/usr/bin/env bash
# Generates a flat APT repository from .deb files:
#   repo/
#   ├── debs/*.deb
#   ├── Packages / Packages.bz2 / Packages.gz
#   ├── Release      (обязателен для Sileo: запрашивает <repo>/Release)
#   └── index.html   (иначе корень отдаёт 404)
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

SHA256_CMD=(sha256sum)
command -v sha256sum >/dev/null 2>&1 || SHA256_CMD=(shasum -a 256)

shopt -s nullglob
debs=("$SRC"/*.deb)
if [[ ${#debs[@]} -eq 0 ]]; then
	echo "error: no .deb files in $SRC" >&2
	exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT/debs"
cp -f "${debs[@]}" "$OUT/debs/"

# Иконка источника: Sileo ищет RepoIcon.png / RepoIcon@2x.png (и CydiaIcon*).
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$SCRIPT_DIR")"
if compgen -G "$ROOT/assets/*.png" >/dev/null; then
	cp -f "$ROOT/assets/"*.png "$OUT/"
fi

(
	cd "$OUT"
	dpkg-scanpackages -m debs /dev/null > Packages
	bzip2 -9fk Packages
	gzip -9c Packages > Packages.gz

	# Release нужен Sileo: он запрашивает <repo>/Release и проверяет
	# в нём Architectures (архитектуру устройства) и Components.
	# Поле Origin Sileo использует как название репозитория.
	{
		echo "Origin: Ayplane"
		echo "Label: Ayplane"
		echo "Version: 1.0"
		echo "Suite: stable"
		echo "Codename: stable"
		echo "Date: $(date -Ru)"
		echo "Architectures: iphoneos-arm iphoneos-arm64"
		echo "Components: main"
		echo "Description: Ayplane — APT repository of jailbreak tweaks"
		echo "SHA256:"
		for f in Packages Packages.bz2 Packages.gz; do
			printf ' %s %s %s\n' \
				"$("${SHA256_CMD[@]}" "$f" | cut -d' ' -f1)" \
				"$(( $(wc -c < "$f") ))" "$f"
		done
	} > Release

	cat > index.html <<'HTML'
<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Ayplane</title>
<style>
  body { font-family: -apple-system, "Segoe UI", sans-serif; max-width: 40rem;
         margin: 3rem auto; padding: 0 1rem; color: #222; }
  code { background: #f2f2f2; padding: .25rem .5rem; border-radius: 6px;
         display: inline-block; margin: .4rem 0; font-size: 1.05rem; }
  h1 { display: flex; align-items: center; gap: .6rem; margin-bottom: .2rem; }
  h1 img { width: 44px; height: 44px; border-radius: 10px; }
  .sub { color: #777; margin-top: 0; }
</style>
</head>
<body>
<h1><img src="RepoIcon@2x.png" alt=""> Ayplane</h1>
<p class="sub">APT-репозиторий для Sileo / Zebra</p>
<p>Источник для добавления в Sileo:</p>
<code>https://ayone.is-a.dev/repo-sileo/</code>
<p>Файлы: <a href="Release">Release</a> · <a href="Packages">Packages</a> ·
<a href="debs/">debs/</a></p>
</body>
</html>
HTML
)

echo "=== APT repository written to $OUT:"
cat "$OUT/Release"
echo
echo "=== Packages:"
grep -E '^(Package|Version|Architecture):' "$OUT/Packages"
