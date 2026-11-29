#!/bin/sh
# Publish site/ to the nginx root used by openzclick.147.ovh.
# Run from the repository root: sh site/deploy/install.sh
set -eu

ROOT=/var/www/openzclick
SRC=site

[ -f "$SRC/index.html" ] || { echo "run me from the repository root" >&2; exit 1; }

sudo mkdir -p "$ROOT"
# downloads/ holds the binaries published from the release; it is never in the
# repository, so it must survive the mirror.
sudo rsync -a --delete --exclude deploy --exclude README.md --exclude downloads "$SRC"/ "$ROOT"/

# Cache-busting: the stylesheet is served immutable for a year, so its URL must
# carry the hash of its own bytes. Stamped on the deployed copy, never guessed.
HASH=$(sha256sum "$ROOT/assets/css/style.css" | cut -c1-8)
sudo python3 - "$ROOT/index.html" "$HASH" <<'PY'
import re, sys
path, h = sys.argv[1], sys.argv[2]
s = open(path, encoding="utf-8").read()
s = re.sub(r'(assets/css/style\.css)(\?v=[0-9a-f]+)?', r'\1?v=' + h, s)
open(path, "w", encoding="utf-8").write(s)
print("css stamped:", h)
PY

sudo chown -R www-data:www-data "$ROOT"

# The vhost is copied on every deploy, so a change in this file is never left
# behind in the repository while the server keeps the old one.
sudo cp "$SRC/deploy/nginx/openzclick.conf" /etc/nginx/sites-available/openzclick
sudo ln -sf /etc/nginx/sites-available/openzclick /etc/nginx/sites-enabled/openzclick

sudo nginx -t
sudo systemctl reload nginx

echo "--- local ---"
curl -sI http://127.0.0.1:8660/ | head -3
echo "--- public ---"
curl -sI https://openzclick.147.ovh/ | head -3
