# W4H Docker

Docker Compose packaging for the **standalone (non-Spark)** W4H Toolkit: `app`, `api`, and a convenience Jupyter service that preloads the **w4h-sample-fitbit-csv-importer**, **w4h-fitbit-wear-compliance**, **w4h-compute-mets** and **w4h-embraceplus-csv-file-importer** contributions. **PostgreSQL is external** — you connect it through the **web UI** after the containers are running (same flow as bare-metal install).

See [ADR-015](https://github.com/USC-InfoLab/w4h-docs/blob/main/dev/ADR-015-docker-deployment-packaging.md) and `w4h-docs/guide/docker-deployment.md`.

## What runs

| Service | Role | Published |
|---|---|---|
| `app` | Vue UI (nginx) — proxies `/api/` and `/docs-media/` | `http://127.0.0.1:5180` (default) |
| `api` | Express API, auth, docs import, audit log | Internal only |
| `notebooks` | Convenience Jupyter + four preloaded contributions: Fitbit CSV importer, wear compliance, METs, EmbracePlus CSV importer (ADR-018) | `127.0.0.1:8888` (`NOTEBOOKS_PORT`) |

## Prerequisites

- Docker and Docker Compose
- Sibling repos for **local builds**: `w4h-api`, `w4h-app`, `w4h-docs`, `w4h-sample-fitbit-csv`, `w4h-sample-fitbit-csv-importer`, `w4h-fitbit-wear-compliance`, `w4h-compute-mets`, `w4h-embraceplus-csv-file-importer`
- Local builds require `w4h-fitbit-wear-compliance`, `w4h-compute-mets` and `w4h-embraceplus-csv-file-importer` (private) checked out next to `w4h-docker`, with read access to all three repositories.
- An external PostgreSQL instance you can reach from Docker (credentials with schema/table privileges), or the built-in one below

## Quick start

```bash
cd w4h-docker
# Build from the sibling checkouts (developers):
docker compose -f docker-compose.yml -f docker-compose.build.yml up -d --wait
# Or run published images (needs pull access to the GHCR packages):
docker compose up -d --wait
```

`docker-compose.yml` alone never builds: `up` pulls an image only when none with that tag exists locally (run `docker compose pull` to fetch a newer one). With `docker-compose.build.yml` added, `up` builds all three images every time (`pull_policy: build`), tagged `dev` unless `W4H_VERSION` is set; unchanged layers come from the build cache, so a rebuild after a sibling change is the only slow one. To avoid typing both files, set `COMPOSE_FILE=docker-compose.yml:docker-compose.build.yml` in `.env`. See [Compose files and images](#compose-files-and-images).

**Built-in database (ADR-031).** No PostgreSQL of your own: create the password once, then add `docker-compose.builtin.yml` (also to the build command above). The setup wizard then offers **Built-in database**.

```bash
mkdir -p secrets && openssl rand -base64 32 > secrets/pg_password
chmod 700 secrets && chmod 644 secrets/pg_password
mkdir -p data/notebooks && chmod 755 data/notebooks
docker compose -f docker-compose.yml -f docker-compose.builtin.yml up -d --wait
```

In built-in mode the API writes the person's API key to `data/notebooks/api_key`, mounted read-only into `notebooks`; an IPython startup file sets `W4H_API_KEY` from it at every kernel start (a `W4H_API_KEY` in `.env` wins). Create `data/notebooks` first, or Docker creates it root-owned and the key is not shared.

In-app **Run** of Python importers is off in this image (`ENV CONTRIBUTION_RUNNER_NO_PYTHON=1` in `api/Dockerfile`, no Python in `api`): the app answers with a pointer to the Jupyter notebooks. **Run analysis…** for SQL contributions (`w4h-sql-compute-mets`) needs that repo checked out next to the API, which the image does not have; use `compute_mets.ipynb` instead.

**Tester kit.** `scripts/build-kit.sh <version>` builds the three images from the sibling checkouts and writes to `dist/`: `images-<version>.tar` (the images plus `postgres:16`), `w4h-<version>.zip` (compose files, launchers, `README-FIRST.md`; no secrets) and `release-<version>.txt` (the commit of every repo). Testers unzip, put the tar in the folder and double-click **Install W4H** (`scripts/w4h.sh install|start|update|backup` on Linux, `scripts/w4h.ps1` behind the `.bat` files on Windows). The launcher creates `secrets/pg_password` and `data/.env` (`TOKEN_SECRET`) once, uses the built-in overlay unless `data/.env` says `W4H_DB_MODE=external`, and `update` writes `backups/w4h-<ts>.dump` before it loads the newest tar and recreates `api`, `app` and `notebooks` (never `db`).

Open **http://127.0.0.1:5180** (default `APP_PORT`).

> **Do not use `http://localhost:5173`** if another dev server (e.g. Crosstown Foundry / Vite) is running — on macOS `localhost` often resolves to `[::1]:5173` and hits the wrong app. W4H Docker defaults to **5180** on **127.0.0.1** to avoid that clash with `npm run dev` on 5173.

### 1. Connect PostgreSQL (in the browser)

The login page shows the **database setup** wizard when nothing is configured yet.

Enter your **external** Postgres host, port, database, user, and password. The API tests the connection, creates the `w4h` schema if needed, imports platform docs, and saves credentials to **`./data/.env`** (persisted on the host).

**If Postgres runs on your machine (not in Docker):** use `host.docker.internal` as the host from the wizard — not `localhost` (`localhost` inside the `api` container is the container itself).

### 2. Create Super admin

After a successful connection, create the initial Super admin account in the UI.

### 3. Use the platform

Follow [Quick Start](https://github.com/USC-InfoLab/w4h-docs/blob/main/quick-start.md) in `w4h-docs` for teams, datasets, and invites.

On later `api` restarts (after DB is configured), the entrypoint waits for Postgres, ensures schema, and re-imports docs from the image.

## Optional compose settings

Copy `.env.example` → `.env` only if you need overrides:

| Variable | Default | Purpose |
|---|---|---|
| `REGISTRY_OWNER`, `W4H_VERSION` | `usc-infolab`, `latest` (`dev` with `docker-compose.build.yml`) | Name the images `ghcr.io/<owner>/w4h-*:<version>`: the tag `docker-compose.yml` pulls, or the tag a local build gets with `docker-compose.build.yml` |
| `COMPOSE_FILE` | unset | `docker-compose.yml:docker-compose.build.yml` makes plain `docker compose` commands build from the sibling checkouts |
| `BCRYPT_ROUNDS` | `12` | bcrypt cost for password hashes |
| `APP_PORT` | `5180` | Host port of the app |
| `APP_BIND` | `127.0.0.1` | Interface the app port binds. `127.0.0.1` = this computer only; `0.0.0.0` on a server (then set `APP_URL` to its public address) |
| `NOTEBOOKS_PORT` | `8888` | Host port of Jupyter (`notebooks`); change it for a second install on one machine |
| `APP_URL` | `http://127.0.0.1:5180` | Public app URL (invites, docs placeholders) |
| `API_PUBLIC_URL` | `{APP_URL}/api` | Public API URL for docs |
| `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASS`, `SMTP_FROM`, `SMTP_SECURE`, `SMTP_REPLY_TO` | empty (`SMTP_PORT` 587) | Optional outbound mail. Also required for **Request access** (ADR-028). Passed to `api` only when set here; a value set here (or exported in the shell) overrides Platform Admin → Settings: a Settings save works until the next `api` restart, then this value applies again. Leave unused lines out; a blank `SMTP_HOST=` counts as set |
| `ACCESS_REQUEST_ALLOWED_DOMAINS` | `usc.edu` | Email domains allowed to request access (comma-separated, exact match) |
| `REPORT_MAX_BYTES` | `8388608` | Largest published notebook report, in bytes (ADR-029; 8 MB) |
| `TELEMETRY_TO` | empty | Mailbox for Platform Admin → Usage **Send to W4H team** (ADR-031). Passed to `api` only when set; empty disables Send |
| `W4H_API_KEY` | empty | For the bundled `notebooks` service after you generate a key in the UI |
| `W4H_DATASET_ID` | `sample-fitbit-csv` | Catalog dataset id the preloaded importer notebook targets |
| `W4H_PROJECT_ID`, `W4H_DAILY_WEAR_PCT`, `W4H_OVERALL_WEAR_PCT`, `W4H_WEAR_WINDOWS` | empty, `60`, `60`, `08:00-20:00` | Wear-compliance protocol settings for `wear_compliance.ipynb`; `compute_mets.ipynb` also reads `W4H_PROJECT_ID` |
| `W4H_DEFAULT_WEIGHT_KG` | `70` | Fallback weight for `compute_mets.ipynb` when a subject has no logged weight nearby |
| `VITE_JUPYTER_URL` | `http://127.0.0.1:8888` | Baked into the app image so **Managed JupyterLab** links work in the project workspace. Local builds only: published (GHCR) images always bake the default |

**Do not** put database passwords in this file unless you intentionally want to pre-seed `./data/.env` yourself. Normal flow is UI-driven setup.

`TOKEN_SECRET` is auto-generated on first database setup and stored in `./data/.env`.

## Preloaded notebooks

The `notebooks` service starts with `docker compose up -d` (ADR-015). It preloads four notebooks in `/home/jovyan/work` from the Contributions catalog, plus the paired **w4h-sample-fitbit-csv** package. It is not a project notebook registry ([ADR-018](https://github.com/USC-InfoLab/w4h-docs/blob/main/dev/ADR-018-contributions-catalog.md)).

| Notebook | Contribution |
|---|---|
| [`import_fitbit_csv.ipynb`](https://github.com/USC-InfoLab/w4h-sample-fitbit-csv-importer) | `w4h-sample-fitbit-csv-importer` |
| `wear_compliance.ipynb` | `w4h-fitbit-wear-compliance` |
| `compute_mets.ipynb` | `w4h-compute-mets` |
| `import_embraceplus_csv_file.ipynb` | `w4h-embraceplus-csv-file-importer` (pick the Empatica `*.csv` files in the browser; no host folder is mounted) |

```bash
# After login: Profile → API keys → generate key, add to .env:
# W4H_API_KEY=w4h_sk_...
docker compose up -d --no-build --force-recreate notebooks   # `restart` does not re-read .env; --no-build skips the rebuild
docker compose logs notebooks   # Jupyter URL + token (append ?token=… to open Lab)
```

Open `import_fitbit_csv.ipynb`. Create the target dataset in the UI (or use `W4H_DATASET_ID`) before running the import cells. Run the importer first: `wear_compliance.ipynb` and `compute_mets.ipynb` read the data it loads (see the [docker-deployment guide § Contribution notebooks](https://github.com/USC-InfoLab/w4h-docs/blob/main/guide/docker-deployment.md), section "Contribution notebooks", for their settings). The app’s **Managed JupyterLab** link (project workspace) points at `http://127.0.0.1:8888`; you still need the token from the logs.

Researchers can also use **external** notebooks (local Jupyter, VS Code, HPC) with the same personal API key — the bundled service is convenience only.

## How it works

- **UI → database:** Browser → `app` (nginx) → `api` → Postgres. DB credentials live in `./data/.env` on the host, mounted at `/app/persist/.env` inside the `api` container (`W4H_ENV_FILE=/app/persist/.env`).
- **Host `./data` ownership:** the `api` entrypoint starts as root and runs Node as the user that owns `./data` on the host. Files inside `./data` that belong to someone else (e.g. written with `sudo`) are handed to that owner on each start, so the setup wizard can save `./data/.env` (no EACCES) and the files stay yours. If `./data` belongs to root (Docker created it because it was missing, or rootless Docker maps your user to root), Node runs as the image's `w4h` user instead and you need `sudo` to edit those files. Create `./data` yourself before the first start to avoid that. Node never runs as root. The entrypoint stops with a `FATAL` line in `docker compose logs api` if that user cannot write `./data`.
- **Docs:** `w4h-docs` is baked into the `api` image; imported on setup and on each start when DB is configured.
- **Production app build:** `VITE_API_URL=/api/` — single origin, no per-deployment frontend rebuild.

## Compose files and images

| File | Use | Images |
|---|---|---|
| `docker-compose.yml` | Every install; no sibling checkouts needed | Runs `ghcr.io/${REGISTRY_OWNER:-usc-infolab}/w4h-{api,app,notebooks}:${W4H_VERSION:-latest}`; never builds. `up` pulls only a missing image; `docker compose pull` fetches a newer one. `restart: unless-stopped` |
| `docker-compose.build.yml` | Overlay for local builds, needs the sibling checkouts | `-f docker-compose.yml -f docker-compose.build.yml`: builds the same names, tagged `${W4H_VERSION:-dev}`. `pull_policy: build`: `up` always builds (unless `--no-build`) and never pulls |
| `docker-compose.ci.yml` | Overlay for `.github/workflows/publish.yml` only | `docker compose -f docker-compose.yml -f docker-compose.build.yml -f docker-compose.ci.yml build --push`: adds the registry build cache and the `<version>` + `latest` (or `next` for prereleases) tags |
| `docker-compose.builtin.yml` | Overlay for the built-in database (ADR-031) | Adds `db` (`postgres:16`, volume `w4h_pgdata`, no published port) and hands `secrets/pg_password` to `api` and `db`; `api` reads the file itself |

The GHCR packages are private while `w4h-docker` and the notebook contributions are private repositories: pulling needs `docker login ghcr.io` with read access.

Releases: pushing a `v*` tag (or a manual dispatch from `main`) runs `publish.yml`. It builds `w4h-docker` at the tag, `w4h-api` and `w4h-app` from `feat/docker-local-db` (ADR-031; back to `master`/`main` once merged), and the other siblings from their default branches, then records every commit in the `release-<version>.txt` workflow artifact.

The `notebooks` build checks that every preloaded notebook guards its own `pip install` cell (`notebooks/check-install-guards.py`; the image patches nothing). A contribution checkout without that guard fails the build; see Troubleshooting.

## Troubleshooting

**Port already allocated after upgrading**

- Stacks started before the Compose project was named `w4h` run as project `w4h-docker` (the folder name), and those containers keep the app and notebook ports. Stop them once with `docker compose -p w4h-docker down`, then `up` again. `./data` is untouched.

**Setup wizard cannot reach Postgres**

- Use `host.docker.internal` (Mac/Windows Docker Desktop) or the real DB hostname/IP.
- Confirm Postgres accepts connections from Docker (firewall, `listen_addresses`, pg_hba).

**Wrong app / Crosstown Foundry on port 5173**

Another Vite app may be listening on `[::1]:5173`. Use **`http://127.0.0.1:5180`** (W4H Docker default), not `localhost:5173`.

**I already have `w4h-api/.env` with database settings**

Docker does not read `w4h-api/.env`. Copy the `DB_*` (and `TOKEN_SECRET` if present) lines into `w4h-docker/data/.env` (`sudo` only if `./data` is not owned by you, see *Permission denied* below), then `docker compose restart api`.

**Lost config after `docker compose down`**

- Credentials should persist in `w4h-docker/data/.env`. Do not delete `./data` unless you intend to reset.

**Permission denied editing or deleting files in `./data`**

- Happens when `./data` is owned by root (Docker created it) or was first started with an older image that always chowned it to the image's `w4h` user. Use `sudo`, or stop the stack and `sudo chown "$USER:$(id -g)" data` so the next start runs as you (the entrypoint then re-owns the files inside).

**Build fails — missing Dockerfile**

- Layout must be `W4H/w4h-docker`, `W4H/w4h-api`, `W4H/w4h-app`, `W4H/w4h-docs`, plus the five sibling repos for the `notebooks` image: `w4h-sample-fitbit-csv`, `w4h-sample-fitbit-csv-importer`, `w4h-fitbit-wear-compliance`, `w4h-compute-mets` and `w4h-embraceplus-csv-file-importer`.
- `w4h-fitbit-wear-compliance`, `w4h-compute-mets` and `w4h-embraceplus-csv-file-importer` are private — clone them with an account that can read them, or the `notebooks` build fails.

**`notebooks` build fails: `Unguarded pip-install cell in: …wear_compliance.ipynb`**

- The `w4h-fitbit-wear-compliance` checkout predates its install-guard fix (PR #1, branch `fix/notebook-install-guard`). Check out a ref that includes it, or `feature/wp2-cli` once that PR is merged. CI builds the default branch, so the same applies to releases.

**Code changes do not show up / `up` tries to pull from `ghcr.io`**

- `docker-compose.yml` alone never builds: it runs whatever image has that tag locally, pulling only if there is none. `docker compose pull` fetches the published tag; add `-f docker-compose.build.yml` (or set `COMPOSE_FILE`, see *Quick start*) to build from the sibling checkouts.
- `pull access denied` / `denied` from `ghcr.io`: the packages are private; `docker login ghcr.io`, or build locally.

## Out of scope

- Postgres container (by design)
- Spark deployment (Dep-02), TRE / JupyterHub
- `fft_approximate` — install on your Postgres server separately; see [docker-deployment guide § Optional: approximate-query extension](https://github.com/USC-InfoLab/w4h-docs/blob/main/guide/docker-deployment.md#optional-approximate-query-extension-fft_approximate) for the install path and platform gotchas
