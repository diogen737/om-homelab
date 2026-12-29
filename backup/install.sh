#!/bin/bash
# Install nightly backup (root). Usage: sudo backup/install.sh [path/to/.env.restic]
# Needs backup/.env.restic (copy backup/.env.example.restic, fill in).

set -Eeuo pipefail

if [[ "$EUID" -ne 0 ]]; then
	echo "❌ This script must be run as root"
	exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_SRC="${1:-$SCRIPT_DIR/.env.restic}"
ENV_DST=/etc/restic-backup.env

trap 'echo "❌ Failed at line $LINENO"' ERR

check_env() {
	if [[ ! -f "$ENV_SRC" ]]; then
		echo "❌ $ENV_SRC not found. Copy $SCRIPT_DIR/.env.example.restic and fill it in."
		exit 1
	fi
	# Subshell: do not leak secrets into this shell.
	if ! (
		set -a
		# shellcheck source=/dev/null
		source "$ENV_SRC"
		[[ -f "${DOCKER_COMPOSE_FILE:-}" ]]
	); then
		echo "❌ DOCKER_COMPOSE_FILE in $ENV_SRC is unset or not a file"
		exit 1
	fi
}

main() {
	check_env

	install -m 600 -o root -g root "$ENV_SRC" "$ENV_DST"
	install -m 700 -o root -g root "$SCRIPT_DIR/restic-backup.sh" /usr/local/sbin/restic-backup.sh
	install -m 644 -o root -g root "$SCRIPT_DIR/backup.service" "$SCRIPT_DIR/backup.timer" /etc/systemd/system/
	install -d -m 700 /var/cache/restic

	systemctl daemon-reload
	systemctl enable --now backup.timer
	systemctl list-timers backup.timer --no-pager
}

main
