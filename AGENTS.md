# AGENTS.md — W4H Docker

Agent instructions for the Wearables for Health (W4H) multi-repo workspace. The shared W4H architecture overview (all repos, concepts, flows) is at the end of this file.

## Workspace map

| Repo | Role |
|------|------|
| **w4h-docker** (this repo) | Docker Compose packaging (Flexible mode, non-Spark) |
| **w4h-docs** | Product docs, ADRs, MVP — baked into the `api` image |
| **w4h-app** | Vue UI — built into the `app` image |
| **w4h-api** | Express API — built into the `api` image |
| **w4h-sample-fitbit-csv** | Fitbit CSV sample package (baked into `notebooks` image) |
| **w4h-sample-fitbit-csv-importer** | Fitbit CSV importer contribution (preloaded in `notebooks`) |
| **w4h-load-json** | JSON ingest contribution (catalog only; not preloaded here) |

Open these together via `w4h-repos.code-workspace` when changing cross-cutting behavior.

## Source of truth

- Packaging decisions: `w4h-docs/dev/ADR-015-docker-deployment-packaging.md`
- Setup guide: `w4h-docs/guide/docker-deployment.md`
- Contributions catalog: `w4h.contributions` (ADR-018) — the `notebooks` service preloads **w4h-sample-fitbit-csv-importer**, not legacy `w4h-notebooks` or hand-rolled samples.

## Product model (locked)

- **PostgreSQL is external** — credentials are saved via the web UI to `./data/.env`, not compose `.env`.
- The `notebooks` service is a **single-user convenience Jupyter** (ADR-015), not project notebook tracking (ADR-018) and not TRE JupyterHub (ADR-006).
- W4H does **not** store `.ipynb` blobs. Further notebooks users add are theirs.
- Catalog index of record is **`w4h.contributions`** in Postgres (seeded by `w4h-api`), not `registry/packages.json`.
- **Request access** (ADR-028) needs SMTP and `APP_URL` in the `api` container, or the public form answers "temporarily unavailable". `ACCESS_REQUEST_ALLOWED_DOMAINS` (default `usc.edu`) and `REPORT_MAX_BYTES` (ADR-029) are passed through `docker-compose.yml`; keep that list in step with `w4h-api/.env.example`.
- Contributions that need a **Python checkout** (importers, `run.sh`) cannot run inside the `api` container yet (MVP D-31); the Analytics-tab wear/METs summary refresh and charts need no Python and do work.

## This repository

| Service | Build context | Notes |
|---|---|---|
| `api` | `../w4h-api` + `../w4h-docs` | Entrypoint: `api/docker-entrypoint.mjs`. Persist: `./data` → `/app/persist` |
| `app` | `../w4h-app` | `VITE_API_URL=/api/`, optional `VITE_JUPYTER_URL` for Managed JupyterLab link |
| `notebooks` | `./notebooks` + importer + sample repos | Preloads `import_fitbit_csv.ipynb`; reads `W4H_API_KEY` from env |

Default published ports: app `127.0.0.1:5180`, notebooks `127.0.0.1:8888`.

## Change discipline

- Keep Dockerfiles and compose scoped to packaging — do not duplicate API or app business logic here.
- When the Contributions catalog changes which tool is the Docker demo, update `notebooks/Dockerfile`, README, and `w4h-docs/guide/docker-deployment.md` together.
- Do not commit `./data/.env` (database credentials after UI setup).

## Cross-repo changes

1. API contract / schema → **w4h-api** first.
2. UI env vars baked at build (`VITE_*`) → **w4h-app** + this repo's `app/Dockerfile`.
3. Product-visible packaging behavior → **w4h-docs** ADR-015 and docker guide.

<!-- BEGIN w4h-system-overview: identical in every W4H repo's AGENTS.md. Edit all copies together. -->

## W4H system overview (shared across all repos)

**W4H (Wearables for Health) Toolkit** loads wearable-device data into PostgreSQL, organizes it by team, project and dataset, controls access, and runs curated analyses on it. Each signal is a **GeoMTS** (Geospatial Multivariate Time Series) table whose roles (`subject`, `time`, optional `geo`, `values[]`) are stored in `w4h.tables.mapping_json`, not in fixed column names. Three repos form the platform, one packages it, and the rest are **contributions** listed in the in-app catalog (`w4h.contributions`).

| Repo | Role |
|---|---|
| `w4h-api` | Express API and Postgres DDL (`w4h` schema): auth, ACL, ingest, catalog, contribution runner, SQL engine. Port 2026 |
| `w4h-app` | Vue 3 + Vite SPA; talks only to `w4h-api`. Port 5173 |
| `w4h-docs` | Product rules, MVP, ADRs and guides; imported by the API as in-app Help. Owns product decisions |
| `w4h-docker` | Compose stack (`api`, `app`, `notebooks`) built from sibling repos; Postgres is external |
| `w4h-sample-fitbit-csv`, `w4h-sample-icde-demo-csv` | Synthetic sample CSVs plus `manifest.yaml` (ICDE includes a `gps_track` geo signal) |
| `w4h-sample-fitbit-csv-importer`, `w4h-sample-icde-demo-csv-importer` | Runnable importers (notebook, CLI, `run.sh`) for those samples |
| `w4h-fitbit-csv-file-importer` | Runnable importer for user-supplied Fitbit CSVs: profile headers, review a drafted mapping, ingest |
| `w4h-sql-compute-mets` | SQL contribution (YAML + SQL template) that `w4h-api` executes in-process |
| `fft_approximate` | Postgres C extension, catalog slug `fft-approximate`; no API involvement |
| `w4h-demo-approximate-queries` | Notebook comparing `fft_approximate` with exact averages over direct Postgres |

**Main flows:**

1. **Ingest:** importers post 500-row chunks to `POST /datasets/:id/import/csv-batch`. `lib/ingest-csv.js` creates `ds_<dataset_id>.<table_prefix>_<signal>` and upserts its `w4h.tables` mapping.
2. **In-app Run (ADR-022):** `POST /contributions/:slug/run` makes `lib/contribution-runner.js` spawn `../<slug>/run.sh` with the user's `W4H_API_KEY`, `W4H_API_BASE` and `W4H_DATASET_ID`. Stdout lines `@@PROGRESS@@ {json}` drive the progress bar.
3. **SQL analytics (ADR-023):** `lib/sql-contribution-engine.js` reads `../<slug>/manifest.yaml` and `sql/`, binds identifiers from `w4h.tables`, and runs in-process. There is no free-SQL endpoint.
4. **Extensions:** the operator installs `fft_approximate` on their Postgres; notebooks call it directly.

**Layout:** clone every repo as a sibling in one folder. The API finds contributions at `../<slug>` (override `CONTRIBUTION_RUNNER_REPO_ROOT`) and docs at `DOCS_REPO_PATH=../w4h-docs`.

**Cross-repo changes:** `w4h-api` first (regenerate `API_INDEX.md`), then `w4h-app`, then `w4h-docs`. Catalog rows are seeded in `w4h-api/data/schema.sql`. Start at `w4h-docs/dev/mvp.md` and `w4h-docs/dev/ADR-README.md` for decisions, and `w4h-docs/dev/developer-setup.md` for local setup, getting an API key, test personas, troubleshooting, per-repo test commands, default branches and a glossary. Do not commit or push unless asked; never commit `.env` files, API keys or participant data.

<!-- END w4h-system-overview -->
