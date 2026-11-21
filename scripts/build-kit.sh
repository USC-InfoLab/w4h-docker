#!/usr/bin/env bash
# Build the tester kit from the sibling checkouts (ADR-031):
#   scripts/build-kit.sh 0.2.0-pilot.1
# Output in dist/:
#   images-<ver>.tar     the 3 W4H images + postgres:16 (docker save)
#   w4h-<ver>.zip        compose files, launchers, scripts, README (no secrets, no .env)
#   release-<ver>.txt    commit of every repo that went into the images
# Hand testers both the zip and the tar; the tar goes inside the unzipped folder.
set -euo pipefail

VER="${1:-${W4H_VERSION:-}}"
[[ "$VER" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || { echo "usage: $0 <semver>, e.g. 0.2.0-pilot.1" >&2; exit 2; }

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
OWNER="${REGISTRY_OWNER:-usc-infolab}"
DIST="$ROOT/dist"
KIT="$DIST/w4h-$VER"
PG_IMAGE=postgres:16

REPOS=(w4h-docker w4h-api w4h-app w4h-docs w4h-sample-fitbit-csv w4h-sample-fitbit-csv-importer
       w4h-fitbit-wear-compliance w4h-compute-mets w4h-embraceplus-csv-file-importer)

# Record the commits first; a dirty tree is flagged, not refused (local pilot builds).
mkdir -p "$DIST"
release="$DIST/release-$VER.txt"
{
  echo "## w4h $VER (built $(date -u +%Y-%m-%dT%H:%M:%SZ))"
  for r in "${REPOS[@]}"; do
    sha=$(git -C "../$r" rev-parse HEAD)
    branch=$(git -C "../$r" rev-parse --abbrev-ref HEAD)
    dirty=""; [ -z "$(git -C "../$r" status --porcelain --untracked-files=normal)" ] || dirty=" (uncommitted changes)"
    printf '* %-34s %s %s%s\n' "$r" "$sha" "$branch" "$dirty"
  done
} > "$release"
cat "$release"

files=(-f docker-compose.yml -f docker-compose.build.yml)
# Local-only overlay (e.g. VPN network: host for builds); never shipped.
[ -f docker-compose.build.local.yml ] && files+=(-f docker-compose.build.local.yml)
# One more overlay for this build only (e.g. a sibling worktree as a build context).
# release-<ver>.txt records the ../<repo> checkouts, so note any override by hand.
[ -n "${W4H_KIT_EXTRA_COMPOSE:-}" ] && files+=(-f "$W4H_KIT_EXTRA_COMPOSE") && echo "* extra overlay: $W4H_KIT_EXTRA_COMPOSE" >> "$release"

export W4H_VERSION="$VER" REGISTRY_OWNER="$OWNER"
GIT_COMMIT="$(git -C ../w4h-api rev-parse HEAD)"
APP_GIT_COMMIT="$(git -C ../w4h-app rev-parse --short HEAD)"
export GIT_COMMIT APP_GIT_COMMIT
# COMPOSE_FILE from a local .env must not add or drop files here.
COMPOSE_FILE= docker compose "${files[@]}" build api app notebooks

images=("ghcr.io/$OWNER/w4h-api:$VER" "ghcr.io/$OWNER/w4h-app:$VER" "ghcr.io/$OWNER/w4h-notebooks:$VER" "$PG_IMAGE")
docker image inspect "$PG_IMAGE" >/dev/null 2>&1 || docker pull "$PG_IMAGE"
echo "saving images -> dist/images-$VER.tar"
docker save -o "$DIST/images-$VER.tar" "${images[@]}"

rm -rf "$KIT"
mkdir -p "$KIT/scripts"
cp docker-compose.yml docker-compose.builtin.yml .env.example README.md "$KIT/"
cp scripts/w4h.sh scripts/w4h.ps1 "$KIT/scripts/"
cp kit/* "$KIT/"
cp "$release" "$KIT/"
# Pin the kit to the images in the tar; nothing else goes in the kit's .env.
printf 'W4H_VERSION=%s\nREGISTRY_OWNER=%s\n' "$VER" "$OWNER" > "$KIT/.env"
# W4H team mailbox for Platform Admin -> Usage "Send" (ADR-031); testers never type it.
if [ -n "${TELEMETRY_TO:-}" ]; then
  printf 'TELEMETRY_TO=%s\n' "$TELEMETRY_TO" >> "$KIT/.env"
else
  echo "warning: TELEMETRY_TO not set; Send to W4H team stays disabled in this kit" >&2
fi

# The kit must never carry secrets or install state.
# (No `| grep -q`: under pipefail a SIGPIPE on the left side would let a match through.)
state="$(find "$KIT" \( -name pg_password -o -path '*/data/*' -o -name '*.dump' -o -name credentials.local.md \) -print)"
[ -z "$state" ] || { echo "kit contains install state; refusing: $state" >&2; exit 1; }
hits="$(grep -rIlE 'w4h_sk_[A-Za-z0-9]|TOKEN_SECRET=[0-9a-f]{16}|DB_PASSWORD=.' "$KIT" || [ $? -eq 1 ])"
[ -z "$hits" ] || { echo "kit contains a credential-looking value; refusing: $hits" >&2; exit 1; }

rm -f "$DIST/w4h-$VER.zip"
(cd "$DIST" && zip -qr "w4h-$VER.zip" "w4h-$VER")
echo "kit: dist/w4h-$VER.zip  images: dist/images-$VER.tar  commits: dist/release-$VER.txt"
