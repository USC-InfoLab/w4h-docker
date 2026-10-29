# AGENTS.md — W4H Docker

Agent instructions for the Wearables for Health (W4H) multi-repo workspace.

## Workspace map

| Repo | Role |
|------|------|
| **w4h-docker** (this repo) | Docker Compose packaging (Flexible mode, non-Spark) |
| **w4h-docs** | Product docs, ADRs, MVP — baked into the `api` image |
| **w4h-app** | Vue UI — built into the `app` image |
| **w4h-api** | Express API — built into the `api` image |
| **w4h-sample-fitbit-csv** | Fitbit CSV sample package (baked into `notebooks` image) |
| **w4h-sample-fitbit-csv-importer** | Fitbit CSV importer contribution (preloaded in `notebooks`) |
| **w4h-fitbit-wear-compliance** | Wear-compliance contribution (private; preloaded in `notebooks`) |
| **w4h-compute-mets** | METs contribution (private; preloaded in `notebooks`) |
| **w4h-load-json** | JSON ingest contribution (catalog only; not preloaded here) |

Open these together via `w4h-repos.code-workspace` when changing cross-cutting behavior.

## Source of truth

- Packaging decisions: `w4h-docs/dev/ADR-015-docker-deployment-packaging.md`
- Setup guide: `w4h-docs/guide/docker-deployment.md`
- Contributions catalog: `w4h.contributions` (ADR-018) — the `notebooks` service preloads **w4h-sample-fitbit-csv-importer**, **w4h-fitbit-wear-compliance** and **w4h-compute-mets**, not legacy `w4h-notebooks` or hand-rolled samples.

## Product model (locked)

- **PostgreSQL is external** — credentials are saved via the web UI to `./data/.env`, not compose `.env`.
- The `notebooks` service is a **single-user convenience Jupyter** (ADR-015), not project notebook tracking (ADR-018) and not TRE JupyterHub (ADR-006).
- W4H does **not** store `.ipynb` blobs. Further notebooks users add are theirs.
- Catalog index of record is **`w4h.contributions`** in Postgres (seeded by `w4h-api`), not `registry/packages.json`.
- **Request access** (ADR-028) needs SMTP and `APP_URL` in the `api` container, or the public form answers "temporarily unavailable". `ACCESS_REQUEST_ALLOWED_DOMAINS` (default `usc.edu`) and `REPORT_MAX_BYTES` (ADR-029) are passed through `docker-compose.yml`; keep that list in step with `w4h-api/.env.example`.
- The in-app **Run** of a contribution that needs a checkout (Python importers via `run.sh`, `kind: sql` contributions) does not work in the `api` container yet (MVP D-31). The runner looks under `CONTRIBUTION_RUNNER_REPO_ROOT`, which defaults to `/`; the `w4h` user cannot write there and the image bundles no checkouts. Run the preloaded notebooks in `notebooks` instead. The Analytics-tab wear/METs summary refresh (`POST /datasets/:id/summary/refresh`) and charts are computed inside the API and do work.

## This repository

| Service | Build context | Notes |
|---|---|---|
| `api` | `../w4h-api` + `../w4h-docs` | Entrypoint: `api/container-entrypoint.sh` (chowns `./data`, drops to `w4h`) → `api/docker-entrypoint.mjs`. Persist: `./data` → `/app/persist` |
| `app` | `../w4h-app` | `VITE_API_URL=/api/`, optional `VITE_JUPYTER_URL` for Managed JupyterLab link |
| `notebooks` | `./notebooks` + importer, sample, wear-compliance and METs repos | Preloads `import_fitbit_csv.ipynb`, `wear_compliance.ipynb`, `compute_mets.ipynb`; reads `W4H_API_KEY` from env |

Default published ports: app `127.0.0.1:5180` and notebooks `127.0.0.1:8888` (`docker-compose.prod.yml` publishes the app on all interfaces).

## Change discipline

- Keep Dockerfiles and compose scoped to packaging — do not duplicate API or app business logic here.
- When the Contributions catalog changes which tool is the Docker demo, update `notebooks/Dockerfile`, README, and `w4h-docs/guide/docker-deployment.md` together.
- Do not commit `./data/.env` (database credentials after UI setup).

## Cross-repo changes

1. API contract / schema → **w4h-api** first.
2. UI env vars baked at build (`VITE_*`) → **w4h-app** + this repo's `app/Dockerfile`.
3. Product-visible packaging behavior → **w4h-docs** ADR-015 and docker guide.
