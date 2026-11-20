#!/usr/bin/env bash
# W4H launcher for the tester kit (ADR-031). Run from anywhere:
#   scripts/w4h.sh install|start|update|backup
# install  first run: create secrets/pg_password and data/.env (TOKEN_SECRET) if missing,
#          load images-*.tar if present, start, open the browser
# start    start the stack (built-in or external database, from data/.env W4H_DB_MODE)
# update   back up the built-in database, load the newest images-*.tar (else pull),
#          recreate api/app/notebooks only (db keeps running), wait for the API
# backup   pg_dump -Fc of the built-in database into backups/
set -euo pipefail
umask 077

KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$KIT"

die() { echo "w4h: $*" >&2; exit 1; }
say() { echo "w4h: $*"; }

command -v docker >/dev/null || die "Docker is not installed. Install Docker Desktop (macOS/Windows) or Docker Engine (Linux) first."
docker info >/dev/null 2>&1 || die "Docker is not running. Start Docker Desktop (or the docker service) and try again."
docker compose version >/dev/null 2>&1 || die "Docker Compose v2 is missing (docker compose ...)."

# Value of KEY in an env file, or empty.
env_get() {
  [ -f "$2" ] || return 0
  [ -r "$2" ] || die "cannot read $2"
  sed -n "s/^$1=//p" "$2" | tail -n 1
}

db_mode() { env_get W4H_DB_MODE data/.env; }
app_port() { local p; p="$(env_get APP_PORT .env)"; echo "${p:-5180}"; }

# Built-in overlay unless the wizard chose external PostgreSQL.
compose_files() {
  if [ "$(db_mode)" = external ]; then
    export COMPOSE_FILE=docker-compose.yml
  else
    export COMPOSE_FILE=docker-compose.yml:docker-compose.builtin.yml
  fi
  # Compose splits COMPOSE_FILE on ';' on Windows, ':' elsewhere.
  export COMPOSE_PATH_SEPARATOR=:
}

random_b64() { openssl rand -base64 32; }
random_hex() { openssl rand -hex 64; }

prepare() {
  command -v openssl >/dev/null || die "openssl is required to create the install secrets."
  mkdir -p secrets data backups
  chmod 700 secrets data backups
  if [ ! -s secrets/pg_password ]; then
    random_b64 > secrets/pg_password
    say "created secrets/pg_password (random, per install)"
  fi
  # 644: Postgres and api read it as different uids; secrets/ (700) keeps others out.
  chmod 644 secrets/pg_password
  if [ ! -f data/.env ]; then
    printf 'TOKEN_SECRET=%s\n' "$(random_hex)" > data/.env
    say "created data/.env (TOKEN_SECRET)"
  fi
  chmod 600 data/.env
}

# Newest images-<version>.tar in the kit folder, or empty.
newest_tar() { ls -1 images-*.tar 2>/dev/null | sort -V | tail -n 1 || true; }

# Load the tar and point .env W4H_VERSION at its version.
load_tar() {
  local tar="$1" ver
  ver="${tar#images-}"; ver="${ver%.tar}"
  say "loading $tar (this takes a few minutes)"
  docker load -i "$tar" >/dev/null
  touch .env
  if grep -q '^W4H_VERSION=' .env; then
    sed -i.bak "s/^W4H_VERSION=.*/W4H_VERSION=$ver/" .env
    rm -f .env.bak
  else
    printf 'W4H_VERSION=%s\n' "$ver" >> .env
  fi
  say "using images $ver"
}

status_url() { echo "http://127.0.0.1:$(app_port)/api/config/status"; }

# 1 if the API reports a configured database, else 0 (also when it does not answer).
api_configured() { curl -fsS -m 5 "$(status_url)" 2>/dev/null | grep -c '"configured":true' || true; }

# Wait for the API; if it had a database before the update ($1 = 1), wait for that too:
# /config/status answers 200 even when the database is unreachable.
wait_api() {
  local need="$1" i body
  for i in $(seq 1 36); do
    if body="$(curl -fsS -m 5 "$(status_url)" 2>/dev/null)"; then
      if [ "$need" != 1 ] || printf '%s' "$body" | grep -q '"configured":true'; then return 0; fi
    fi
    sleep 5
  done
  die "API did not come back with its database after 3 minutes. See: docker compose logs api (your backup is in backups/)"
}

open_browser() {
  local url="http://127.0.0.1:$(app_port)"
  say "W4H is running: $url"
  if command -v open >/dev/null && [ "$(uname)" = Darwin ]; then open "$url"
  elif command -v xdg-open >/dev/null; then xdg-open "$url" >/dev/null 2>&1 || true
  fi
}

# External mode: the db container is idle. Remove it only if it never held W4H data
# (no w4h schema); the w4h_pgdata volume is always kept.
cleanup_idle_db() {
  [ "$(db_mode)" = external ] || return 0
  local id has
  id="$(COMPOSE_FILE=docker-compose.yml:docker-compose.builtin.yml docker compose ps -q db 2>/dev/null || true)"
  [ -n "$id" ] || return 0
  has="$(docker exec "$id" psql -U w4h -d w4h -tAc \
    "SELECT 1 FROM information_schema.schemata WHERE schema_name = 'w4h'" 2>/dev/null || echo unknown)"
  if [ -z "$has" ]; then
    docker rm -f "$id" >/dev/null && say "removed the unused built-in database container"
  else
    say "built-in database container holds W4H data; left running (data/.env says external)"
  fi
}

backup() {
  [ "$(db_mode)" != external ] || { say "backup: this install uses your own PostgreSQL; back it up with your usual tools."; return 0; }
  compose_files
  if [ -z "$(docker compose ps -q --status running db 2>/dev/null)" ]; then
    [ -z "$(db_mode)" ] && { say "backup: setup not finished yet; nothing to back up."; return 0; }
    die "the database is not running. Run Start W4H first, then try again."
  fi
  mkdir -p backups && chmod 700 backups
  local out="backups/w4h-$(date +%Y%m%d-%H%M%S).dump"
  if ! docker compose exec -T db pg_dump -U w4h -d w4h -Fc > "$out" || [ ! -s "$out" ]; then
    rm -f "$out"
    die "backup failed; nothing was changed"
  fi
  say "backup written: $out"
}

# One Compose project per kit folder: a second kit would take over this one's containers
# and database volume (with a different pg_password).
check_project() {
  local name files
  name="${COMPOSE_PROJECT_NAME:-$(env_get COMPOSE_PROJECT_NAME .env)}"; name="${name:-w4h}"
  # Table columns: NAME STATUS CONFIG FILES. STATUS and paths may contain spaces: keep from the first '/'.
  files="$(docker compose ls -a 2>/dev/null | awk -v n="$name" '$1 == n { sub(/^[^\/]*/, ""); print }')"
  [ -z "$files" ] && return 0
  if printf '%s\n' "$files" | tr ',' '\n' | grep -qv "^$KIT/"; then
    die "another W4H install (project '$name') runs from a different folder. To keep both, add COMPOSE_PROJECT_NAME=w4h2, APP_PORT=5181 and NOTEBOOKS_PORT=8889 to .env here."
  fi
}

up() {
  check_project
  compose_files
  docker compose up -d --wait
}

case "${1:-}" in
  install)
    prepare
    tar="$(newest_tar)"
    [ -n "$tar" ] && load_tar "$tar"
    up
    open_browser
    ;;
  start)
    prepare
    compose_files
    cleanup_idle_db
    up
    open_browser
    ;;
  update)
    check_project
    prepare
    was="$(api_configured)"
    backup
    tar="$(newest_tar)"
    compose_files
    if [ -n "$tar" ]; then load_tar "$tar"; else docker compose pull api app notebooks; fi
    docker compose up -d --no-deps api app notebooks
    wait_api "$was"
    open_browser
    ;;
  backup)
    check_project
    backup
    ;;
  *)
    echo "usage: $0 install|start|update|backup" >&2
    exit 2
    ;;
esac
