#!/bin/sh
# Publish site/ to the nginx root used by openzclick.147.ovh.
# Run from the repository root: sh site/deploy/install.sh
set -eu

ROOT=/var/www/openzclick
SRC=site

[ -f "$SRC/index.html" ] || { echo "run me from the repository root" >&2; exit 1; }

sudo mkdir -p "$ROOT"
sudo rsync -a --delete --exclude deploy --exclude README.md "$SRC"/ "$ROOT"/
sudo chown -R www-data:www-data "$ROOT"

if [ ! -L /etc/nginx/sites-enabled/openzclick ]; then
  sudo cp "$SRC/deploy/nginx/openzclick.conf" /etc/nginx/sites-available/openzclick
  sudo ln -sf /etc/nginx/sites-available/openzclick /etc/nginx/sites-enabled/openzclick
fi

sudo nginx -t
sudo systemctl reload nginx

echo "--- local ---"
curl -sI http://127.0.0.1:8660/ | head -3
echo "--- public ---"
curl -sI https://openzclick.147.ovh/ | head -3
