#!/bin/bash
# Nightly restic backup. Installed by backup/install.sh to /usr/local/sbin.
# Config: $BACKUP_ENV_FILE (default /etc/restic-backup.env, root:600).
# Flow: dump Immich DB -> stop whole stack -> restic backup/forget/check -> restart stack.

set -Eeuo pipefail
umask 077

if [[ "$EUID" -ne 0 ]]; then
	echo "❌ This script must be run as root"
	exit 1
fi

BACKUP_ENV_FILE="${BACKUP_ENV_FILE:-/etc/restic-backup.env}"
LOCK_FILE=/run/restic-backup.lock
DOCKER_STOPPED=false
DB_DUMP=""
NOW="$(date '+%Y-%m-%d %H:%M:%S')"
HOSTNAME="$(hostname)"

# Single run at a time.
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
	echo "❌ Another backup is running"
	exit 1
fi

if [[ ! -r "$BACKUP_ENV_FILE" ]]; then
	echo "❌ Cannot read $BACKUP_ENV_FILE"
	exit 1
fi
set -a
# shellcheck source=/dev/null
source "$BACKUP_ENV_FILE"
set +a

: "${RESTIC_REPOSITORY:?}" "${RESTIC_PASSWORD:?}"
: "${TELEGRAM_BOT_TOKEN:?}" "${TELEGRAM_CHAT_ID:?}"
: "${DOCKER_COMPOSE_FILE:?}" "${XDG_CACHE_HOME:?}"
DB_DUMP="${IMMICH_DB_BACKUP_LOCATION:-$XDG_CACHE_HOME/immich-database.sql}"
REPO_DIR="$(dirname "$DOCKER_COMPOSE_FILE")"

# Token goes via stdin config so it never shows in `ps`. Never fails the caller.
send_telegram() {
	local message="$1"
	curl -s --max-time 20 -K - \
		--data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
		--data-urlencode "text=${message}" \
		--data-urlencode "disable_notification=true" \
		>/dev/null <<<"url = \"https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage\"" \
		|| true
}

on_error() {
	local line="$1"
	trap - ERR
	echo "❌ Failed at line ${line}"
	send_telegram "❌ Backup FAILED on ${HOSTNAME} at ${NOW} (line ${line})"
}

cleanup() {
	local rc=$?
	trap - ERR
	set +e
	echo "🧹 Cleaning up..."
	[[ -n "$DB_DUMP" ]] && rm -f "$DB_DUMP"

	if [[ "$DOCKER_STOPPED" == true ]]; then
		if ! docker compose -f "$DOCKER_COMPOSE_FILE" start >/dev/null; then
			echo "❌ Failed to restart containers"
			send_telegram "⚠️ ${HOSTNAME}: containers failed to restart after backup. Run: docker compose up -d"
			rc=1
		fi
	fi
	exit "$rc"
}

trap 'on_error $LINENO' ERR
trap cleanup EXIT

prepare() {
	echo "💾 Preparing database backup..."
	install -d -m 700 "$(dirname "$DB_DUMP")"
	# -i, not -t: a TTY would turn \n into \r\n and corrupt the dump.
	docker exec -i immich_postgres pg_dumpall --clean --if-exists --username=postgres >"$DB_DUMP"

	# Truncated dump = failed backup.
	if ! tail -n 5 "$DB_DUMP" | grep -q 'PostgreSQL database cluster dump complete'; then
		echo "❌ DB dump incomplete"
		return 1
	fi

	# Set before stop: a partial stop must still be restarted.
	DOCKER_STOPPED=true
	docker compose -f "$DOCKER_COMPOSE_FILE" stop
}

backup() {
	echo "📦 Backing up data..."
	# --- Run restic backup ---
	# /srv/open-gym/coach-auth (live provider token) is excluded on purpose: only data/ is saved.
	BACKUP_OUTPUT=$(
		restic backup \
			"$DB_DUMP" \
			"$REPO_DIR/env" \
			/srv/jellyfin/config \
			/srv/immich \
			/srv/nginx-proxy-manager \
			/srv/samba \
			/srv/open-gym/data \
			--exclude /srv/immich/library/encoded-video \
			--exclude /srv/immich/library/thumbs \
			--exclude /srv/immich/cache \
			--no-scan \
			--json
	)

	# --- Get added bytes ---
	ADDED_BYTES=$(echo "$BACKUP_OUTPUT" | jq -r 'select(.message_type=="summary") | .data_added')
	ADDED_HUMAN=$(numfmt --to=iec "$ADDED_BYTES")

	# --- Prune old snapshots ---
	restic forget \
		--keep-daily 7 \
		--keep-weekly 4 \
		--keep-monthly 2 \
		--prune

	# --- Verify repo structure + random 5% of data ---
	restic check --read-data-subset=5%

	# --- Get total repo size ---
	STATS_OUTPUT=$(restic stats --mode raw-data --json)
	TOTAL_BYTES=$(echo "$STATS_OUTPUT" | jq -r '.total_size')
	TOTAL_HUMAN=$(numfmt --to=iec "$TOTAL_BYTES")
}

main() {
	START_TIME=$(date +%s)
	prepare
	backup

	END_TIME=$(date +%s)
	DURATION=$((END_TIME - START_TIME))

	# Get remaining space on backup device (for local repositories)
	if [[ "$RESTIC_REPOSITORY" == /* ]]; then
		AVAILABLE_BYTES=$(df -B1 "$RESTIC_REPOSITORY" 2>/dev/null | tail -1 | awk '{print $4}')
		AVAILABLE_HUMAN=$(numfmt --to=iec "$AVAILABLE_BYTES" 2>/dev/null || echo "N/A")
	else
		AVAILABLE_HUMAN="N/A (remote repo)"
	fi

	send_telegram "✅ Backup SUCCESS on ${HOSTNAME}
💾 Added: ${ADDED_HUMAN}
📦 Repo size: ${TOTAL_HUMAN}
💿 Free space: ${AVAILABLE_HUMAN}
⏱️ Duration: ${DURATION}s"
}

main
