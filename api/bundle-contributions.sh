#!/bin/sh
# Prepare every runnable contribution in the image; fail the build if one is missing (ADR-031 §10).
set -eu
schema=$1 root=$2
slugs=$(sed -n "/SET runnable = true/,/;/p" "$schema" | grep -o "'w4h-[a-z0-9-]*'" | tr -d "'")
[ -n "$slugs" ] || { echo "no runnable contributions found in schema.sql" >&2; exit 1; }
# Local junk from the checkouts never ships.
for d in "$root"/*; do
  rm -rf "$d/.git" "$d/.venv" "$d"/*.egg-info "$d/.pytest_cache" "$d"/.env "$d"/out
  find "$d" -name __pycache__ -type d -prune -exec rm -rf {} +
done
for slug in $slugs; do
  d="$root/$slug"
  [ -d "$d" ] || { echo "runnable contribution $slug is not in the build" >&2; exit 1; }
  [ -f "$d/run.sh" ] || { [ -f "$d/manifest.yaml" ] && continue; echo "$slug has no run.sh" >&2; exit 1; }
  sed -i 's/\r$//' "$d/run.sh"; chmod 755 "$d/run.sh"
  # The same environment run.sh would create on first use, so it never needs the network.
  python3 -m venv "$d/.venv"
  "$d/.venv/bin/pip" install --quiet --no-cache-dir -e "$d"
  touch "$d/.venv/.installed"
  echo "bundled $slug"
done
