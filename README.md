<h1 align="center">om-homelab</h1>

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

Docker Compose and configuration for my personal homelab: reverse proxy, VPN, media server, photos, monitoring, dashboard.

> **Important:** These settings are specific to my personal homelab (paths, users, timezone, hardware). If you use this repo as reference or a starting point, **adjust everything to your own environment**—paths, usernames, passwords, timezone, domains, and hardware (GPU/transcoding backend). Do not run as-is.

---

## Contents

| Path | Purpose |
| ---- | ------- |
| `docker-compose.yml` | Entry point. `include:`s every stack below, so `docker compose up -d` starts all. Needs Compose ≥ 2.20. |
| `compose/proxy.yml` | Nginx Proxy Manager, NetBird routing peer |
| `compose/immich.yml` | Immich (server, ML, Valkey, Postgres) on a private `immich` network |
| `compose/opengym.yml` | openGym (api + web) |
| `compose/monitoring.yml` | Beszel (hub + agent), Homepage, docker-socket-proxy |
| `compose/apps.yml` | Jellyfin, ConvertX |
| `env/*.env.example` | Per-stack env templates. Copy to `env/<stack>.env`, **change all `change-me` values**. |
| `config/` | Host files: `smb.conf` (Samba), `hwaccel.transcoding.yml` (Immich), `setup.sh`, `.bashrc`, `network-interfaces` |
| `backup/` | Nightly restic backup (script, systemd service/timer, installer) |
| `homepage/` | Homepage dashboard config and background image |
| `renovate.json` | Dependency updates (images pinned by digest) |

---

## Services

- **Nginx Proxy Manager** — Reverse proxy and TLS. Publishes 80 and 443; admin UI (81) stays internal.
- **NetBird** — VPN routing peer, host network.
- **Jellyfin** — Media server, GPU passthrough (`/dev/dri/renderD128`). Localhost only; access via NPM.
- **Immich** — Photos/videos. VAAPI transcoding (switch `service:` in `compose/immich.yml` for other hardware). Db and Valkey are reachable only inside the `immich` network.
- **openGym** — Workout app (api on its own network, web on the shared one).
- **Beszel** — Server monitoring (hub + host agent).
- **Homepage** — Dashboard. Reads container state through docker-socket-proxy.
- **ConvertX** — File converter. Set `CONVERTX_ACCOUNT_REGISTRATION=true` only until your account exists.
- **Samba** — Runs on the host, not in compose. Config in `config/smb.conf`.

---

## Setup

```sh
# once
docker network create homelab-network
docker network create opengym-network

for f in env/*.env.example; do cp "$f" "${f%.example}"; done   # then edit each
docker compose config -q
docker compose up -d
```

Notes:

1. **Paths** — `/srv/...` and `/mnt/...` are for this host; adjust in `compose/*.yml` and `env/immich.env`.
2. **Project name** — Compose uses the directory name. Keep it stable, or named volumes are recreated empty.
3. **Migrating from the old single `.env`** — Split into `env/*.env`. Immich keys renamed: `IMMICH_UPLOAD_LOCATION`→`UPLOAD_LOCATION`, `IMMICH_DB_DATA_LOCATION`→`DB_DATA_LOCATION`, `IMMICH_DB_CACHE_LOCATION`→`CACHE_LOCATION`, `IMMICH_DB_PASSWORD|USERNAME|DATABASE_NAME`→`DB_PASSWORD|USERNAME|DATABASE_NAME`. New: `CONVERTX_*`.
4. **Hardening** — Containers drop all capabilities except those listed per service. If one fails to start with a permission error, add the missing capability in its `cap_add`.
5. **Homepage** — Use a dedicated low-privilege NPM user for the widget, not the admin.
6. **Immich install** — See the [official guide](https://docs.immich.app/install/docker-compose); this repo is tailored to this homelab.

---

## Backup

Nightly at 03:00. Dumps the Immich DB, **stops all containers**, runs restic backup/forget/check (5% data sample), restarts, reports via Telegram.

```sh
cp backup/.env.example.restic backup/.env.restic   # edit
sudo backup/install.sh                             # installs to /etc/restic-backup.env (600), /usr/local/sbin, systemd
sudo systemctl start backup.service                # test run
```

Not covered: offsite copy (repo is local, `/mnt/backups`).

---

## License

MIT — see [LICENSE](LICENSE).
