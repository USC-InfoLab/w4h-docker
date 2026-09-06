# W4H Docker runbook

Local dev stack, production deploy, versioned image releases, and build timing.
Run all Docker commands on a real host (not inside the VS Code Flatpak sandbox — it
has no Docker socket).

---

## 1. Local dev stack

From `w4h-docker/`:

```sh
# One-time: the stale data/.env points DB_HOST at a host that doesn't exist,
# which makes the api container hang 60s then exit unhealthy. Clear it so the
# API boots without a DB and you configure Postgres in the browser wizard.
sudo mv data/.env data/.env.bak        # data/ is owned by the container uid → sudo

docker compose build
docker compose up -d --wait            # blocks until api is healthy, then starts app + notebooks
docker compose logs -f                 # watch; Ctrl-C when settled
```

Open <http://127.0.0.1:5180> → **database setup wizard**:

| Field | Value |
|---|---|
| Host | `host.docker.internal` |
| Port | `5432` |
| User / Password | `postgres` / `admin123` |
| Database | `w4h_local` — create first: `createdb -U postgres w4h_local` |

A fresh `data/.env` (new `TOKEN_SECRET`) is written. Then create the initial **Super admin**.

**If the wizard can't reach Postgres** (Linux host DB): `postgresql.conf` →
`listen_addresses = '*'`; `pg_hba.conf` → `host all all 172.16.0.0/12 scram-sha-256`;
reload. Test: `docker compose exec api node -e "new (require('pg').Client)({host:'host.docker.internal',port:5432,user:'postgres',password:'admin123',database:'w4h_local'}).connect().then(()=>console.log('ok')).catch(e=>{console.error(e.message);process.exit(1)})"`

**Verify:** `docker compose ps` → 3 up, `api (healthy)`;
`curl -fsS http://127.0.0.1:5180/api/config/status` → JSON.

The git-ignored `docker-compose.override.yml` (build `network: host`, VPN workaround) is
picked up automatically for local builds and never ships.

---

## 2. Credentials ledger

All W4H logins live in **`w4h-docker/credentials.local.md`** (git-ignored). Fill it by hand.

The **dev Super admin** row is also copied into `../w4h-app/.env` so the SPA prefills the
Sign in form:

```
VITE_APP_ADMIN_EMAIL=...
VITE_APP_ADMIN_NAME=...
VITE_APP_ADMIN_PASSWORD=...
```

Rebuild the app after changing those: `docker compose build app && docker compose up -d app`.

---

## 3. Two local test accounts (separate mailboxes)

As Super admin at <http://127.0.0.1:5180>:

1. **Platform Admin → Teams** → create `Local Test` (a non-admin user needs ≥1 team).
2. **Platform Admin → Users → Add user** → email = real mailbox #1, role **User**, team
   `Local Test` → **Save**. The response shows an **invite link** (with SMTP off no mail is
   sent — copy the link directly).
3. Open the invite link → set name + password → account active. Record it in the ledger.
4. Repeat for mailbox #2.

Log in with email + password (`POST /users/login`, bcrypt). Reset later with
`cd ../w4h-api && node bin/w4h reset-password <email>`.

Real invite/reset emails (optional): set `SMTP_*` in `data/.env` (or Platform Admin →
Settings), `docker compose restart api`.

---

## 4. Releasing versioned images (GHCR)

**Model:** `main` is always deployable, changes land via PR. A release is an annotated
SemVer tag on `w4h-docker`. Image version == tag.

**One-time GitHub setup** (repo → Settings):
- Variable `REGISTRY_OWNER` = your GitHub account/org that owns the packages.
- Secret `GHCR_PAT` = personal access token with `write:packages` for that account.
- Secret `WORKSPACE_REPO_TOKEN` = fine-grained PAT, read-only **Contents** on the 8
  `USC-InfoLab/w4h-*` source repos (checked out by CI).
- After the first run: at `github.com/users/<owner>/packages`, set `w4h-api`, `w4h-app`,
  `w4h-notebooks` visibility and link each to this repo.

**Cut a release:**

```sh
git switch main && git pull
git tag -a v1.2.3 -m "v1.2.3"
git push origin v1.2.3           # → .github/workflows/publish.yml builds + pushes
```

Produces `ghcr.io/<owner>/w4h-{api,app,notebooks}:1.2.3` and `:latest`, plus a
`:buildcache` image (registry layer cache) and a `release-1.2.3.txt` artifact listing the
exact source commits. `workflow_dispatch` with a `version` input does the same without a tag.

**No CI (manual):** with all sibling repos checked out next to `w4h-docker/`:

```sh
REGISTRY_OWNER=<owner> W4H_VERSION=1.2.3 GIT_COMMIT=$(git rev-parse HEAD) \
  docker compose -f docker-compose.yml -f docker-compose.ci.yml build --push
```

---

## 5. Production

Host needs Docker + Compose, this repo, and an external (managed) Postgres. No sibling
repos, no building — `docker-compose.prod.yml` only.

```sh
# one-time
git clone git@github.com:USC-InfoLab/w4h-docker.git && cd w4h-docker
cp .env.example .env
#   set REGISTRY_OWNER, W4H_VERSION=1.2.3, APP_PORT, APP_URL, API_PUBLIC_URL, SMTP_* 
echo "$GHCR_PAT" | docker login ghcr.io -u <owner> --password-stdin   # if packages private
mkdir -p data

# deploy / upgrade
export W4H_VERSION=1.2.3                                # or edit .env
docker compose -f docker-compose.prod.yml pull
docker compose -f docker-compose.prod.yml up -d --wait  # recreates only changed services

# first run only: open https://<host>/ → DB wizard → create Super admin
```

Put a TLS-terminating reverse proxy (nginx/Caddy) in front of `app` (port `APP_PORT`).

**Rollback:** set `W4H_VERSION` to the previous tag → `pull` (layers cached) → `up -d --wait`.
**Backups:** `w4h-docker/data/` (holds `data/.env` with `TOKEN_SECRET` + DB creds) **and**
the external Postgres — the DB's own backup schedule.

---

## 6. Build / spin-up timing

```sh
bin/timed.sh                              # local: build + up→healthy seconds
bin/timed.sh -f docker-compose.prod.yml   # prod path: build is a no-op, times pull→healthy
```

**Layer-cache check after changing one component:**

```sh
bin/timed.sh                                                    # baseline
touch ../w4h-api/routes/config.js
docker compose build --progress=plain 2>&1 | grep -E 'CACHED|npm ci|playwright'
bin/timed.sh                                                    # rebuild ≪ baseline
```

Both Dockerfiles copy `package*.json` and install deps **before** copying source, so editing
`routes/*.js` or `src/*` reuses the dependency layer. The slow `api` layer
(`npm ci --omit=dev` + `playwright install --with-deps chromium`, minutes) rebuilds only when
`package-lock.json` changes. In CI the `:buildcache` registry image carries that layer between
runners.

---

## File map

| File | Purpose | Committed |
|---|---|---|
| `docker-compose.yml` | local build stack (now also carries `image:` names) | yes |
| `docker-compose.override.yml` | local build `network: host` (VPN workaround) | no |
| `docker-compose.prod.yml` | production: pull images, no build | yes |
| `docker-compose.ci.yml` | CI build overlay: registry cache + release tags | yes |
| `.github/workflows/publish.yml` | tag-triggered build + push to GHCR | yes |
| `bin/timed.sh` | build + up→healthy timing | yes |
| `credentials.local.md` | all W4H logins (fill by hand) | no |
| `.env` / `.env.example` | compose vars (`REGISTRY_OWNER`, `W4H_VERSION`, …) | `.env` no |
| `data/` | persisted `data/.env`; owned by container uid (use `sudo`) | no |
