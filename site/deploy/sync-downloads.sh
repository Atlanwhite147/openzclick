#!/bin/sh
# Keep /var/www/openzclick/downloads in step with the latest GitHub release.
#
# The site serves the binaries itself, under names that never change:
#   openzclick-setup.exe, openzclick-windows-x64.zip,
#   openzclick-macos.zip, openzclick-android.apk
#
# Each file is downloaded, checked against the size and the sha256 digest the
# GitHub API publishes for the asset, and only then moved into place. A file
# that fails the check is never published.
#
# Usage:  sh site/deploy/sync-downloads.sh          # sync, verbose
#         sh site/deploy/sync-downloads.sh --quiet  # for cron
set -eu

REPO="Atlanwhite147/openzclick"
DEST="${DEST:-/var/www/openzclick/downloads}"
QUIET=0
[ "${1:-}" = "--quiet" ] && QUIET=1

say() { [ "$QUIET" = 1 ] || printf '%s\n' "$*"; }
die() { printf 'sync-downloads: %s\n' "$*" >&2; exit 1; }

command -v curl >/dev/null || die "curl is missing"
command -v python3 >/dev/null || die "python3 is missing"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# asset name on GitHub      name published by the site
cat > "$TMP/map" <<'EOF'
openzclick-setup.exe	openzclick-setup.exe
openzclick-windows-x64.zip	openzclick-windows-x64.zip
openzclick-macos.zip	openzclick-macos.zip
app-release.apk	openzclick-android.apk
EOF

say "release $REPO/latest"
curl -fsSL -H "Accept: application/vnd.github+json" \
  "https://api.github.com/repos/$REPO/releases/latest" -o "$TMP/release.json" \
  || die "cannot read the GitHub API"

python3 - "$TMP/release.json" "$TMP/map" > "$TMP/plan" <<'PY'
import json, sys
release = json.load(open(sys.argv[1]))
assets = {a["name"]: a for a in release.get("assets", [])}
for line in open(sys.argv[2]):
    src, dst = line.rstrip("\n").split("\t")
    a = assets.get(src)
    if not a:
        print(f"MISSING\t{src}\t\t\t", file=sys.stderr)
        continue
    digest = (a.get("digest") or "").replace("sha256:", "")
    print("\t".join([src, dst, str(a["size"]), digest, a["browser_download_url"]]))
PY

[ -s "$TMP/plan" ] || die "no matching asset in the latest release"
sudo mkdir -p "$DEST"

fail=0
while IFS="$(printf '\t')" read -r src dst size digest url; do
  say "-- $src -> $dst"
  curl -fsSL --retry 3 --retry-delay 2 "$url" -o "$TMP/$src" || { echo "download failed: $src" >&2; fail=1; continue; }

  got_size=$(stat -c %s "$TMP/$src")
  [ "$got_size" = "$size" ] || { echo "size mismatch for $src: $got_size != $size" >&2; fail=1; continue; }

  if [ -n "$digest" ]; then
    got_sha=$(sha256sum "$TMP/$src" | cut -d' ' -f1)
    [ "$got_sha" = "$digest" ] || { echo "sha256 mismatch for $src: $got_sha != $digest" >&2; fail=1; continue; }
  else
    got_sha=$(sha256sum "$TMP/$src" | cut -d' ' -f1)
    echo "no digest published for $src, keeping sha256 $got_sha" >&2
  fi

  if [ -f "$DEST/$dst" ] && [ "$(sha256sum "$DEST/$dst" | cut -d' ' -f1)" = "$got_sha" ]; then
    say "   unchanged ($size bytes)"
    continue
  fi

  sudo install -m 0644 -o www-data -g www-data "$TMP/$src" "$DEST/.$dst.new"
  sudo mv "$DEST/.$dst.new" "$DEST/$dst"
  say "   published ($size bytes, sha256 $got_sha)"
done < "$TMP/plan"

[ "$fail" = 0 ] || die "at least one file failed its check"

# A small manifest, so the page can say which version it is actually serving
# instead of promising one the binaries are not.
VERSION=$(python3 -c "import json;d=json.load(open('$TMP/release.json'));print(d.get('name') or d.get('tag_name'))")
TAG=$(python3 -c "import json;d=json.load(open('$TMP/release.json'));print(d['tag_name'])")
{
  printf 'version: %s\n' "$VERSION"
  printf 'tag: %s\n' "$TAG"
  printf 'synced: %s\n' "$(date -u '+%Y-%m-%d %H:%M UTC')"
  for f in openzclick-setup.exe openzclick-windows-x64.zip openzclick-macos.zip openzclick-android.apk; do
    [ -f "$DEST/$f" ] || continue
    printf 'sha256 %s: %s\n' "$f" "$(sha256sum "$DEST/$f" | cut -d' ' -f1)"
  done
} > "$TMP/version.txt"
sudo install -m 0644 -o www-data -g www-data "$TMP/version.txt" "$DEST/.version.txt.new"
sudo mv "$DEST/.version.txt.new" "$DEST/version.txt"
say "manifest: $VERSION"

say "done"
