#!/bin/sh
# Runs as root, then drops privileges for the Node process.
# Node runs as whoever owns /app/persist (the host's ./data), so ./data/.env stays
# readable and editable by that host user and by host-side launchers.
# Node never runs as uid 0 or gid 0: a root-owned ./data (Docker created it because
# it was missing, or rootless Docker maps your user to root) is handed to the
# image's w4h user instead. With no bind mount, the image's own /app/persist (w4h) is used.
set -e

owner=$(stat -c %u:%g /app/persist)
case "$owner" in
  0:*)
    echo "[entrypoint] /app/persist (host ./data) is owned by root; using the image's w4h user." \
         "Under rootless Docker the host user loses direct access to ./data." >&2
    owner=w4h:w4h
    ;;
  65534:*)
    echo "[entrypoint] FATAL: /app/persist owner is not mapped into the container (userns-remap?)." >&2
    exit 1
    ;;
  *:0)
    owner="${owner%%:*}:$(id -g w4h)"
    ;;
esac

# Re-own anything inside not owned by $owner (files written with sudo, installs
# first started by an image that always chowned ./data to w4h). -h: never follow symlinks.
# Best effort: chown fails on NFS root_squash, rootless Docker or a :ro mount; the
# write check below decides whether Node can still run.
find /app/persist -xdev \( ! -user "${owner%%:*}" -o ! -group "${owner##*:}" \) \
  -exec chown -h "$owner" {} + \
  || echo "[entrypoint] WARNING: could not re-own some files in /app/persist (host ./data)." >&2

# Fail now, not at the first settings save, if Node cannot write ./data or ./data/.env
# (mode bits, :ro mount, network filesystem).
if ! gosu "$owner" sh -c ': > /app/persist/.w4h-write-test && rm /app/persist/.w4h-write-test \
    && { [ ! -e /app/persist/.env ] || [ -w /app/persist/.env ]; }'; then
  echo "[entrypoint] FATAL: user $owner cannot write /app/persist (host ./data) or its .env. Check owner, mode and mount." >&2
  exit 1
fi

# gosu sets HOME from /etc/passwd, which has no entry (or no writable home) for most host uids.
exec gosu "$owner" env HOME=/tmp node /app/docker-entrypoint.mjs
