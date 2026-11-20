#!/bin/sh
# Runs as root, then drops privileges for the Node process.
# Node runs as whoever owns /app/persist (the host's ./data), so ./data/.env stays
# readable and editable by that host user and by host-side launchers. When ./data
# belongs to root (Docker created it), Node never runs as root: /app/persist is
# chowned to the image's w4h user instead, so the wizard can write ./data/.env
# without EACCES. With no bind mount, the image's own /app/persist (w4h) is used.
set -e

owner=$(stat -c %u:%g /app/persist)
case "$owner" in
  0:*)
    chown -R w4h:w4h /app/persist
    owner=w4h:w4h
    ;;
esac
# The owner uid may not exist in /etc/passwd; HOME=/app is not writable for it.
export HOME=/tmp
exec gosu "$owner" node /app/docker-entrypoint.mjs
