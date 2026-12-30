# AGENTS.md

Personal homelab IaC: Docker Compose stacks + host config for one Linux host. Public repo: no secrets, no new real hostnames/IPs.

## Layout
- `docker-compose.yml` — only `include:` of `compose/*.yml` (one stack per file). `docker compose up -d` starts all.
- `env/<stack>.env` (gitignored) from `env/<stack>.env.example`. Interpolation only; use `env_file:` only for Immich (official vars).
- `config/` — host files (`smb.conf`, `hwaccel.transcoding.yml`, `setup.sh`, `.bashrc`).
- `backup/` — restic + systemd timer; secrets in `/etc/restic-backup.env` (from `.env.example.restic`).
- `homepage/config/` — dashboard YAML; secrets via `{{HOMEPAGE_VAR_*}}`.

## Rules
- Paths in included files are relative to that file (`../config/...`).
- `homelab-network`, `opengym-network` are external, pre-created; declare identically in every file that uses them.
- New service: image `tag@sha256` (Renovate), `restart: unless-stopped`, healthcheck, `no-new-privileges`, `cap_drop: ALL` + minimal `cap_add`, log rotation, only the env it needs.
- Datastores (db, redis) join a private stack network, never `homelab-network`.
- Raw docker socket only for beszel-agent; everything else via `docker-socket-proxy`.
- Publish ports on `127.0.0.1` unless public by design; expose via NPM.
- New persistent `/srv/...` path → add to `backup/restic-backup.sh`. Never back up `coach-auth`.
- Keep project dir name stable (named volumes depend on it).
- New/renamed var → update `env/*.env.example`. Keep README in sync.

## Verify (no docker on dev machine; run on host)
- `bash -n backup/*.sh config/setup.sh`
- `docker compose config -q`
