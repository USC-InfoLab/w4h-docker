#!/bin/sh
# Time a build + bring-up. Any args are passed straight to `docker compose`.
#   bin/timed.sh                              # local build stack
#   bin/timed.sh -f docker-compose.prod.yml   # prod pull path (build is a no-op)
#
# To see what layer caching saved after changing one component:
#   bin/timed.sh                                          # baseline
#   echo '// cache probe' >> ../w4h-api/routes/config.js  # a real content edit (touch does not
#                                                         # invalidate BuildKit's content-keyed cache)
#   bin/timed.sh                                          # rebuild — should be seconds, not minutes
#   sed -i '$d' ../w4h-api/routes/config.js               # remove the probe line
set -e
cd "$(dirname "$0")/.."

t0=$(date +%s)
docker compose "$@" pull --ignore-buildable   # prod file: fetch the published tag, not a stale local image
docker compose "$@" build;                        t1=$(date +%s)
docker compose "$@" up -d --wait --no-build;      t2=$(date +%s)

echo
echo "pull+build:  $((t1 - t0))s"
echo "up->healthy: $((t2 - t1))s"
echo "total:       $((t2 - t0))s"
echo
docker compose "$@" ps
