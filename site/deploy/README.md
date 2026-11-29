# openzclick.147.ovh — how this site is actually served

Static files, no build step. They are served by nginx on the mini PC (`hermes`,
100.73.187.55) on `127.0.0.1:8660`, and published by the **existing** Cloudflare
tunnel `hermes-local` — the connector that already runs on that machine. No port
is opened anywhere, no origin certificate to renew: TLS ends at Cloudflare.

```
internet ──► Cloudflare edge (TLS) ──► tunnel hermes-local ──► 127.0.0.1:8660 (nginx) ──► /var/www/openzclick
```

| Piece | Where |
|---|---|
| files | `/var/www/openzclick` (owned by `www-data`) |
| vhost | `/etc/nginx/sites-available/openzclick`, listen `127.0.0.1:8660` |
| tunnel ingress | `~/.cloudflared/config.yml`, tunnel `b3b55161-4264-40ea-a986-52a708306a29` |
| connector | `cloudflared-hermes.service` (enabled, systemd) |
| DNS | `openzclick.147.ovh` CNAME → `b3b55161-4264-40ea-a986-52a708306a29.cfargotunnel.com`, proxied |

The tunnel on the Tencent VPS (`Equily-Tencent`) is untouched: it carries
`agent.147.ovh` and the other hostnames of that box.

## Update the site

From the repository root:

```sh
rsync -a --delete --exclude deploy --exclude README.md site/ /var/www/openzclick.tmp/
sudo rsync -a --delete /var/www/openzclick.tmp/ /var/www/openzclick/
sudo chown -R www-data:www-data /var/www/openzclick
rm -rf /var/www/openzclick.tmp
curl -sI http://127.0.0.1:8660/ | head -3
```

`deploy/install.sh` does the same in one go.

## First install on a fresh machine

```sh
sudo mkdir -p /var/www/openzclick
sudo rsync -a --delete --exclude deploy --exclude README.md site/ /var/www/openzclick/
sudo chown -R www-data:www-data /var/www/openzclick
sudo cp site/deploy/nginx/openzclick.conf /etc/nginx/sites-available/openzclick
sudo ln -sf /etc/nginx/sites-available/openzclick /etc/nginx/sites-enabled/openzclick
sudo nginx -t && sudo systemctl reload nginx
```

Then the tunnel side, once:

```sh
# add to ~/.cloudflared/config.yml, above the catch-all http_status:404
#   - hostname: openzclick.147.ovh
#     service: http://127.0.0.1:8660
cloudflared tunnel --config ~/.cloudflared/config.yml ingress validate
sudo systemctl restart cloudflared-hermes
```

And the DNS record (Cloudflare API, zone `bfcfdeb10d3b4e890baaa99565579b0b`):

```
POST /zones/<zone>/dns_records
{"type":"CNAME","name":"openzclick","content":"b3b55161-4264-40ea-a986-52a708306a29.cfargotunnel.com","proxied":true}
```

## The downloads are served by the site

`/var/www/openzclick/downloads/` holds the four published binaries under names
that never change:

| File served | Asset on GitHub | Size |
|---|---|---:|
| `openzclick-setup.exe` | `openzclick-setup.exe` | 11 MB |
| `openzclick-windows-x64.zip` | `openzclick-windows-x64.zip` | 13 MB |
| `openzclick-macos.zip` | `openzclick-macos.zip` | 19 MB |
| `openzclick-android.apk` | `app-release.apk` | 57 MB |

The HTML links to `downloads/<file>` with the `download` attribute, so a click
saves the file instead of opening a release page. GitHub keeps the history, the
sources and the checksums; it is no longer the way to get a binary.

That directory is **not** in the repository, and `install.sh` excludes it from
the rsync, otherwise every deploy would delete it.

Refresh it with:

```sh
sh site/deploy/sync-downloads.sh          # verbose
sh site/deploy/sync-downloads.sh --quiet  # cron
```

The script reads `releases/latest` from the GitHub API, downloads each asset,
refuses it if the size or the `sha256` digest published by the API does not
match, and only then replaces the published file: it downloads into a temp name
in the same directory, then `mv`, which is atomic on one filesystem. A half
downloaded file is never visible under the real name, and a file whose digest is
unchanged is not touched at all.

It runs **hourly**, from a systemd timer on this machine (the GitHub workflow
cannot reach the server: nothing is listening on the public side, everything goes
through the tunnel):

```
openzclick-downloads.timer  ->  openzclick-downloads.service
OnCalendar=hourly, Persistent=true, RandomizedDelaySec=180
```

```sh
systemctl list-timers 'openzclick*'
journalctl -u openzclick-downloads -n 20
sudo systemctl start openzclick-downloads.service   # force a run now
```

Every run rewrites `downloads/version.txt`, which the page fetches to say what it
is actually serving:

```
version: openzclick 0.3.4
tag: latest
synced: 2026-11-29 15:09 UTC
sha256 openzclick-setup.exe: 99576830…
```

nginx serves these four paths with `Content-Type: application/octet-stream`
(`application/vnd.android.package-archive` for the APK), `Content-Disposition:
attachment` and `Cache-Control: max-age=300`, so a new build shows within five
minutes instead of being cached for a year. Cloudflare's free plan caps a
proxied response at 100 MB: the largest file here is 57 MB, so it fits, but a
future build above that limit would have to stay on GitHub.

## The stylesheet carries its own hash

`install.sh` computes `sha256(assets/css/style.css)` truncated to eight
characters and rewrites `assets/css/style.css?v=<hash>` in the deployed
`index.html`. The origin serves CSS with `max-age=31536000, immutable`, so a
change of byte gives a change of URL, and a browser or a CDN edge can never show
an old stylesheet. The same stamp must be added by hand to any new stylesheet or
script; `grep -o 'style\.css[^"]*' /var/www/openzclick/index.html` is the check.

The zone setting `browser_cache_ttl` was set to `0` (respect the origin headers);
before that, Cloudflare rewrote every `Cache-Control` to four hours and a version
bump was the only way out.

## Checks

```sh
curl -sI https://openzclick.147.ovh/                     # 200, text/html
curl -s  https://openzclick.147.ovh/ | grep -c MyWhoosh  # > 0
curl -sI https://openzclick.147.ovh/assets/css/style.css # 200, max-age
```

A `530` or `1033` means the connector is down; `404` from Cloudflare means the
ingress rule or the DNS record is missing.

## The tutorial video: a stable name, so the HTML never changes

`media/tuto-windows.mp4` and `media/tuto-windows-poster.webp` are served by the
site and referenced by those fixed paths. A new render is dropped in by
overwriting the two files, without touching `index.html`.

```sh
cp new-tutorial.mp4   site/media/tuto-windows.mp4
cp new-poster.webp    site/media/tuto-windows-poster.webp
sh site/deploy/install.sh
# then purge /media/tuto-windows.mp4 and /media/tuto-windows-poster.webp
```

Constraints for the file: H.264 + AAC in MP4, `-movflags +faststart` so playback
starts before the 2 MB are downloaded, a 16:9 poster at 1280×720, and **no
Advanced-mode screen anywhere in the edit**.

## A new subdomain resolves nowhere for a while: that is a negative cache, not a DNS bug

A resolver that answered NXDOMAIN for the name *before* the record existed keeps
that answer for the zone's SOA minimum (1800 s on `147.ovh`). Until it expires,
`getent hosts` and the browser say the name does not exist, while the
authoritative servers and any resolver that had not been asked yet return the CNAME.
Diagnose without touching the configuration:

```sh
dig +short openzclick.147.ovh @raina.ns.cloudflare.com   # the truth
dig +short openzclick.147.ovh @1.1.1.1                   # a public resolver
dig openzclick.147.ovh @192.168.1.1 | grep -A2 AUTHORITY # the negative TTL left
```

On this LAN the router (`192.168.1.1`) forwards to the ISP resolvers, which is
where the stale NXDOMAIN lives. Nothing to fix: wait for the SOA countdown, and
check again. `9.9.9.9` answers `REFUSED` in France for legal reasons, so it is
not a useful probe here.


## Caching: purge the edge after a deploy

File names carry no fingerprint, so Cloudflare will happily serve an old
`style.css` after a change. Two things to know:

- the zone's **Browser Cache TTL** (Cache → Configuration) is set to 4 hours and
  overrides the origin's `max-age`, so the browser keeps an asset that long;
- after deploying, purge the two URLs before checking:

```sh
POST /zones/bfcfdeb10d3b4e890baaa99565579b0b/purge_cache
{"files":["https://openzclick.147.ovh/","https://openzclick.147.ovh/assets/css/style.css"]}
```

The HTML is `DYNAMIC` at the edge (5 min at the origin), so it refreshes on its
own; the assets are what need the purge.

