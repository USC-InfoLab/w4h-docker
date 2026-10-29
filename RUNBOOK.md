# W4H Docker runbook

Local dev stack, production deploy, versioned image releases, and build timing.
Run all Docker commands on a real host (not inside the VS Code Flatpak sandbox — it
has no Docker socket).

---

## 1. Local dev stack

From `w4h-docker/`:

```sh
# Only if an old data/.env points DB_HOST at a host that no longer exists: the api
# container retries for 60s, then exits. Move it aside so the API boots without a
# DB and you configure Postgres in the browser wizard. A fresh clone has no
# data/.env, so skip this line.
sudo mv data/.env data/.env.bak        # data/ is owned by the container's w4h user → sudo

docker compose build
docker compose up -d --wait            # blocks until api is healthy, then starts app + notebooks
docker compose logs -f                 # watch; Ctrl-C when settled
```

Open <http://127.0.0.1:5180> → **database setup wizard**:

| Field | Value |
|---|---|
| Host | `host.docker.internal` |
| Port | `5432` |
| User / Password | A Postgres role that can create schemas and tables |
| Database | e.g. `w4h_local` — create it first: `createdb -U <user> w4h_local` |

A fresh `data/.env` (new `TOKEN_SECRET`) is written. Then create the initial **Super admin**.

**If the wizard can't reach Postgres** (Linux host DB): `postgresql.conf` →
`listen_addresses = '*'`; `pg_hba.conf` → `host all all 172.16.0.0/12 scram-sha-256`;
reload. Test: `PGUSER=<user> PGPASSWORD=<password> docker compose exec -e PGUSER -e PGPASSWORD api node -e "new (require('pg').Client)({host:'host.docker.internal',port:5432,database:'w4h_local'}).connect().then(()=>console.log('ok')).catch(e=>{console.error(e.message);process.exit(1)})"`

**Verify:** `docker compose ps` → 3 up, `api (healthy)`;
`curl -fsS http://127.0.0.1:5180/api/config/status` → JSON.

A git-ignored `docker-compose.override.yml` (for example build `network: host` as a VPN
workaround) is picked up automatically by `docker compose`; it is never committed.

---

## 2. Credentials ledger

All W4H logins live in **`w4h-docker/credentials.local.md`** (git-ignored). Fill it by hand;
nothing reads it automatically.

---

## 3. Two local test accounts (separate mailboxes)

As Super admin at <http://127.0.0.1:5180>:

1. **Platform Admin → Teams** → create `Local Test` (a non-admin user needs ≥1 team).
2. **Platform Admin → Users → Add user** → email = real mailbox #1, role **User**, team
   `Local Test` → **Save**. The response shows an **invite link** (with SMTP off no mail is
   sent — copy the link directly).
3. Open the invite link → set name + password → account active. Record it in the ledger.
4. Repeat for mailbox #2.

Log in with email + password (`POST /users/login`, bcrypt). To get someone back in, re-invite
or edit them under Platform Admin → Users. `node bin/w4h reset-password` in `../w4h-api` is the
interactive break-glass reset for an admin; it reads only `w4h-api/.env`, not `data/.env`, so it
targets whatever database that file names.

Real invite/reset emails (optional). Either:

- Platform Admin → Settings: saved to `data/.env`, survives restarts; or
- `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASS`, `SMTP_FROM` (and `SMTP_SECURE`,
  `SMTP_REPLY_TO` if needed) in `w4h-docker/.env`, then `docker compose up -d api` (dev
  stack; add `-f docker-compose.prod.yml` on a production host. `restart` does not re-read `.env`).

Compose passes an `SMTP_*` variable only when it is set in `.env`, and a variable set there
wins over `data/.env` (the API's dotenv never overrides an existing variable). A Settings save
made while an `.env` value is set only holds until the next `api` restart. Use one place, and
leave unused `SMTP_*` lines out of `.env` rather than blank: `SMTP_HOST=` counts as set.

---

## 4. Releasing versioned images (GHCR)

**Model:** `main` is always deployable, changes land via PR. A release is an annotated
SemVer tag on `w4h-docker`. Image version == tag.

**One-time GitHub setup** (repo → Settings):
- Variable `REGISTRY_OWNER` = your GitHub account/org that owns the packages, **lowercase**
  (ghcr.io rejects mixed case; the workflow fails early if it is empty or not lowercase).
- Secret `GHCR_PAT` = personal access token with `write:packages` for that account.
- Secret `WORKSPACE_REPO_TOKEN` = fine-grained PAT, read-only **Contents** on the 7 sibling
  repos CI checks out with it: `w4h-api`, `w4h-app`, `w4h-docs`, `w4h-sample-fitbit-csv`,
  `w4h-sample-fitbit-csv-importer`, `w4h-fitbit-wear-compliance`, `w4h-compute-mets`.
  (`w4h-docker` itself is checked out with the workflow's own token.)
- After the first run: at `github.com/users/<owner>/packages` (or `github.com/orgs/<owner>/packages`
  for an org), set `w4h-api`, `w4h-app`, `w4h-notebooks` visibility and link each to this repo.

**Cut a release:**

```sh
git switch main && git pull
git tag -a v1.2.3 -m "v1.2.3"
git push origin v1.2.3           # → .github/workflows/publish.yml builds + pushes
```

Produces `ghcr.io/<owner>/w4h-{api,app,notebooks}:1.2.3` and `:latest` (a prerelease such as
`1.2.3-rc.1` is tagged `:next` instead, never `:latest`), plus a `:buildcache` image (registry
layer cache) and a `release-1.2.3.txt` artifact listing the exact source commits.

The version must be SemVer (`1.2.3` or `1.2.3-rc.1`); the workflow fails on anything else.
`workflow_dispatch` with a `version` input (no leading `v`) does the same without a tag and
builds `w4h-docker` from the branch you dispatch on. Dispatch from `main` only: nothing else
stops another branch from moving `:latest`.

Only `w4h-docker` is tagged. CI builds `w4h-api` from `master`, `w4h-app` from `main`, and the
other siblings from their default branch, so re-running a tag can pick up newer sibling
commits. `w4h-fitbit-wear-compliance`'s default branch is `feature/wp2-cli`, so a release ships
whatever is on it. `release-1.2.3.txt` records what was actually built.

**No CI (manual):** with all sibling repos checked out next to `w4h-docker/`:

```sh
# GIT_COMMIT is what GET / on the API reports: use the w4h-api commit.
REGISTRY_OWNER=<owner> W4H_VERSION=1.2.3 GIT_COMMIT=$(git -C ../w4h-api rev-parse HEAD) \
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
# required (every compose command fails without them, including down and logs): REGISTRY_OWNER, W4H_VERSION=1.2.3, APP_URL=https://<host>
# optional: APP_PORT, API_PUBLIC_URL, SMTP_* (see section 3)
echo "$GHCR_PAT" | docker login ghcr.io -u <owner> --password-stdin   # if packages private
mkdir -p data

# deploy / upgrade
export W4H_VERSION=1.2.3                                # or edit .env
docker compose -f docker-compose.prod.yml pull
docker compose -f docker-compose.prod.yml up -d --wait  # recreates only changed services

# first run only: open https://<host>/ → DB wizard → create Super admin
```

`docker-compose.prod.yml` publishes `app` on **all host interfaces** at `APP_PORT` (default
5180); the dev stack binds `127.0.0.1` only. Put a TLS-terminating reverse proxy (nginx/Caddy)
in front of it and block the port from outside.

The `notebooks` service stays on `127.0.0.1:8888` (host only), and the published `app` image
has `VITE_JUPYTER_URL=http://127.0.0.1:8888` baked in, so the Managed JupyterLab link works
only for a browser on the production host itself.

**Rollback:** set `W4H_VERSION` to the previous tag → `pull` (layers cached) → `up -d --wait`.
**Backups:** `w4h-docker/data/` (holds `data/.env` with `TOKEN_SECRET` + DB creds) **and**
the external Postgres — the DB's own backup schedule.

---

## 6. Build / spin-up timing

```sh
bin/timed.sh                              # local: build + up→healthy seconds
bin/timed.sh -f docker-compose.prod.yml   # prod path: build is a no-op, times pull→healthy
```

**Layer-cache check after changing one component.** BuildKit keys `COPY` layers on file
content, so `touch` changes nothing; make a real edit:

```sh
bin/timed.sh                                            # baseline
echo '// cache probe' >> ../w4h-api/routes/config.js    # a real content change
bin/timed.sh                                            # far shorter: the dependency layer is reused
sed -i '$d' ../w4h-api/routes/config.js                 # remove the probe line
```

Both Dockerfiles copy `package*.json` and install deps **before** copying source, so editing
`routes/*.js` or `src/*` reuses the dependency layer. The slow `api` layer
(`npm ci --omit=dev` + `playwright install --with-deps chromium`, minutes) rebuilds only when
`package-lock.json` changes (`GIT_COMMIT` is declared after those layers, so a new API commit
does not rebuild them). In CI the `:buildcache` registry image carries that layer between
runners.

---

## File map

| File | Purpose | Committed |
|---|---|---|
| `docker-compose.yml` | local build stack (also carries the `image:` names) | yes |
| `docker-compose.override.yml` | local build `network: host` (VPN workaround) | no |
| `docker-compose.prod.yml` | production: pull images, no build | yes |
| `docker-compose.ci.yml` | CI build overlay: registry cache + release tags | yes |
| `.github/workflows/publish.yml` | tag-triggered build + push to GHCR | yes |
| `bin/timed.sh` | build + up→healthy timing | yes |
| `credentials.local.md` | all W4H logins (fill by hand) | no |
| `.env` / `.env.example` | compose vars (`REGISTRY_OWNER`, `W4H_VERSION`, …) | `.env` no |
| `data/` | persisted `data/.env`; owned by the container's `w4h` user (use `sudo`) | no |
