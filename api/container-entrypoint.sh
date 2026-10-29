#!/bin/sh
# Runs as root so it can fix ownership on the bind-mounted persist volume,
# then drops to the unprivileged w4h user for the actual Node process.
# ./data on the host belongs to whoever cloned the repo (or to root if Docker created it),
# which essentially never matches the uid of the w4h system user inside the image — without
# this, the API gets EACCES the first time it tries to write /app/persist/.env
# during the setup wizard.
set -e

if [ -d /app/persist ]; then
  chown -R w4h:w4h /app/persist
fi

exec gosu w4h node /app/docker-entrypoint.mjs
