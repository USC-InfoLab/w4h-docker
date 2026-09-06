#!/bin/sh
# Time a build + bring-up. Any args are passed straight to `docker compose`.
#   bin/timed.sh                              # local build stack
#   bin/timed.sh -f docker-compose.prod.yml   # prod pull path (build is a no-op)
#
# To see what layer caching saved after changing one component:
#   bin/timed.sh                             # baseline
#   touch ../w4h-api/routes/config.js        # simulate an API code change
#   docker compose build --progress=plain 2>&1 | grep -E 'CACHED|npm ci|playwright'
#   bin/timed.sh                             # rebuild — should be seconds, not minutes
set -e
cd "$(dirname "$0")/.."

t0=$(date +%s); docker compose "$@" build;        t1=$(date +%s)
docker compose "$@" up -d --wait;                 t2=$(date +%s)

echo
echo "build:       $((t1 - t0))s"
echo "up->healthy: $((t2 - t1))s"
echo "total:       $((t2 - t0))s"
echo
docker compose "$@" ps
