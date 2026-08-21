# W4H Docker

Docker Compose packaging for the **standalone (non-Spark)** W4H Toolkit: `app`, `api`, and a convenience Jupyter service that preloads the **w4h-sample-fitbit-csv-importer** contribution. **PostgreSQL is external** — you connect it through the **web UI** after the containers are running (same flow as bare-metal install).

See [ADR-015](https://github.com/USC-InfoLab/w4h-docs/blob/main/dev/ADR-015-docker-deployment-packaging.md) and `w4h-docs/guide/docker-deployment.md`.

## What runs

| Service | Role | Published |
|---|---|---|
| `app` | Vue UI (nginx) — proxies `/api/` and `/docs-media/` | `http://127.0.0.1:5180` (default) |
| `api` | Express API, auth, docs import, audit log | Internal only |
| `notebooks` | Convenience Jupyter + **Fitbit CSV importer** contribution (ADR-018) | `127.0.0.1:8888` |

## Prerequisites

- Docker and Docker Compose
- Sibling repos for **local builds**: `w4h-api`, `w4h-app`, `w4h-docs`, `w4h-sample-fitbit-csv`, `w4h-sample-fitbit-csv-importer`
- An external PostgreSQL instance you can reach from Docker (credentials with schema/table privileges)

## Quick start

```bash
cd w4h-docker
docker compose build
docker compose up -d
```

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
| `APP_PORT` | `5180` | Host port (published on `127.0.0.1` only) |
| `APP_URL` | `http://127.0.0.1:5180` | Public app URL (invites, docs placeholders) |
| `API_PUBLIC_URL` | `{APP_URL}/api` | Public API URL for docs |
| `SMTP_*` | empty | Optional outbound mail |
| `W4H_API_KEY` | empty | For the bundled `notebooks` service after you generate a key in the UI |
| `W4H_DATASET_ID` | `sample-fitbit-csv` | Catalog dataset id the preloaded importer notebook targets |
| `VITE_JUPYTER_URL` | `http://127.0.0.1:8888` | Baked into the app image at build time; **not currently read or displayed anywhere in the app** — no frontend code consumes it yet. Kept as a placeholder build arg for a future "open Jupyter Lab" link. |

**Do not** put database passwords in this file unless you intentionally want to pre-seed `./data/.env` yourself. Normal flow is UI-driven setup.

`TOKEN_SECRET` is auto-generated on first database setup and stored in `./data/.env`.

## Sample notebook

The `notebooks` service starts with `docker compose up -d` (ADR-015). It preloads [`import_fitbit_csv.ipynb`](https://github.com/USC-InfoLab/w4h-sample-fitbit-csv-importer) from the Contributions catalog, plus the paired **w4h-sample-fitbit-csv** package. It is not a project notebook registry ([ADR-018](https://github.com/USC-InfoLab/w4h-docs/blob/main/dev/ADR-018-contributions-catalog.md)).

```bash
# After login: Profile → API keys → generate key, add to .env:
# W4H_API_KEY=w4h_sk_...
docker compose restart notebooks
docker compose logs notebooks   # Jupyter URL + token (append ?token=… to open Lab)
```

Open `import_fitbit_csv.ipynb`. Create the target dataset in the UI (or use `W4H_DATASET_ID`) before running the import cells. To open Jupyter Lab, use the URL + token from `docker compose logs notebooks` above — there is no in-app link to it yet.

Researchers can also use **external** notebooks (local Jupyter, VS Code, HPC) with the same personal API key — the bundled service is convenience only.

## How it works

- **UI → database:** Browser → `app` (nginx) → `api` → Postgres. DB credentials live in `./data/.env` inside the `api` container (`W4H_ENV_FILE=/app/data/.env`).
- **Docs:** `w4h-docs` is baked into the `api` image; imported on setup and on each start when DB is configured.
- **Production app build:** `VITE_API_URL=/api/` — single origin, no per-deployment frontend rebuild.

## Troubleshooting

**Setup wizard cannot reach Postgres**

- Use `host.docker.internal` (Mac/Windows Docker Desktop) or the real DB hostname/IP.
- Confirm Postgres accepts connections from Docker (firewall, `listen_addresses`, pg_hba).

**Wrong app / Crosstown Foundry on port 5173**

Another Vite app may be listening on `[::1]:5173`. Use **`http://127.0.0.1:5180`** (W4H Docker default), not `localhost:5173`.

**I already have `w4h-api/.env` with database settings**

Docker does not read `w4h-api/.env`. Copy the `DB_*` (and `TOKEN_SECRET` if present) lines into `w4h-docker/data/.env`, then `docker compose restart api`.

**Lost config after `docker compose down`**

- Credentials should persist in `w4h-docker/data/.env`. Do not delete `./data` unless you intend to reset.

**Build fails — missing Dockerfile**

- Layout must be `W4H/w4h-docker`, `W4H/w4h-api`, `W4H/w4h-app`, `W4H/w4h-docs`, plus the two Fitbit sample/importer repos for the `notebooks` image.

## Out of scope

- Postgres container (by design)
- Spark deployment (Dep-02), TRE / JupyterHub
- `fft_approximate` — install on your Postgres server separately; see [docker-deployment guide § Optional: approximate-query extension](https://github.com/USC-InfoLab/w4h-docs/blob/main/guide/docker-deployment.md#optional-approximate-query-extension-fft_approximate) for the install path and platform gotchas
