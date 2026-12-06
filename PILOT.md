# W4H pilot package

One computer, its own PostgreSQL 18, everything in images (ADR-031). Needs Docker Desktop with about 15 GB free to build, 8 GB to run, and more for your data.

## Build the images

On the kind of computer that will run them (Mac builds arm64, Windows builds amd64), with the W4H repos side by side.

Build from clean checkouts of the intended merged commits.

**Linux / macOS:**

```bash
export W4H_RELEASE=2026-12-02
export GIT_COMMIT=$(git -C ../w4h-api rev-parse --short HEAD)

docker compose -f docker-compose.pilot.yml -f docker-compose.pilot.build.yml build
```

**Windows PowerShell:**

```powershell
$env:W4H_RELEASE = "2026-12-02"
$env:GIT_COMMIT = (git -C ../w4h-api rev-parse --short HEAD)

docker compose -f docker-compose.pilot.yml -f docker-compose.pilot.build.yml build
```

Set `W4H_RELEASE` to a new value for every release (`W4H_RELEASE=0.4.0-pinet`, or on Windows PowerShell `$env:W4H_RELEASE="0.4.0-pinet"`). A changed value is what triggers the backup on update.

`GIT_COMMIT` identifies the w4h-api source commit used to build the API image. It is reported by the API and included in usage exports.

Set `W4H_SIBLINGS` if the package repos are in another folder, and adjust the path to w4h-api in the commands above accordingly. App/API package version for this line is **0.4.0 — 🌲 Pinet**.

## Publish for testers (Hub, Mac + Windows)

Kits are **not** the images. A tester folder is only `docker-compose.pilot.yml` plus `.env` (`kit.env.example`). Compose names images `${W4H_IMAGE}-{app,api,db}:${W4H_VERSION}` (today `nocera/w4h` + `pilot`). ICDE demo stays on `uscimsc`. Repos on Hub must be **public**.

`scripts/release-pilot` is not written yet. Until it is, do this by hand. Compose **v5 has no** `build --platform`; use the env var below. Always tag the names Compose builds (`nocera/w4h-app:pilot`), not leftover `w4h-app:pilot` — that tag is often the previous architecture.

### Both architectures under one tag

1. Native build on this Mac (arm64), then push **arm64** under a keep tag:

   ```
   docker compose -f docker-compose.pilot.yml -f docker-compose.pilot.build.yml build
   docker tag nocera/w4h-app:pilot nocera/w4h-app:pilot-arm64
   docker tag nocera/w4h-api:pilot nocera/w4h-api:pilot-arm64
   docker tag nocera/w4h-db:pilot  nocera/w4h-db:pilot-arm64
   docker push nocera/w4h-app:pilot-arm64
   docker push nocera/w4h-api:pilot-arm64
   docker push nocera/w4h-db:pilot-arm64
   ```

2. Cross-build Windows (`linux/amd64`) on the Mac — slow; QEMU:

   ```
   DOCKER_DEFAULT_PLATFORM=linux/amd64 docker compose \
     -f docker-compose.pilot.yml -f docker-compose.pilot.build.yml build
   docker tag nocera/w4h-app:pilot nocera/w4h-app:pilot-amd64
   docker tag nocera/w4h-api:pilot nocera/w4h-api:pilot-amd64
   docker tag nocera/w4h-db:pilot  nocera/w4h-db:pilot-amd64
   docker push nocera/w4h-app:pilot-amd64
   docker push nocera/w4h-api:pilot-amd64
   docker push nocera/w4h-db:pilot-amd64
   ```

   After this, local `nocera/w4h-*:pilot` is **amd64**. Rebuild without the env var before running this Mac again.

3. Join into `:pilot` (what kits pull):

   ```
   docker buildx imagetools create -t nocera/w4h-app:pilot nocera/w4h-app:pilot-arm64 nocera/w4h-app:pilot-amd64
   docker buildx imagetools create -t nocera/w4h-api:pilot nocera/w4h-api:pilot-arm64 nocera/w4h-api:pilot-amd64
   docker buildx imagetools create -t nocera/w4h-db:pilot  nocera/w4h-db:pilot-arm64  nocera/w4h-db:pilot-amd64
   ```

   `docker buildx imagetools inspect nocera/w4h-app:pilot` must list **linux/arm64** and **linux/amd64**. Same for api and db.

A plain `docker push …:pilot` of one architecture **replaces** the multi-arch list. Do not do that after step 3.

### App-only update

Rebuild `app` only. Retag existing api and db to a **new** `W4H_VERSION` (Compose uses one version for all three). Push all three; put that version in the kit `.env`. Testers run the same `up -d --wait` (never `down -v`). Data is in named volumes either way. Backup dumps only when `W4H_RELEASE` inside the **db** image changes.

### What testers run

```
docker compose -f docker-compose.pilot.yml pull
docker compose -f docker-compose.pilot.yml up -d --wait
```

Do not pass `docker-compose.pilot.build.yml` to testers. Participant tasks: `w4h-docs/guide/sc-ctsi-pilot-tasks.md`. Relay tokens: `w4h-docs/dev/pilot-mail-relay-runbook.md`. This folder's `.env` is the same shape as a kit; `down` (no `-v`) stops containers and keeps data; the next `up` from Hub is an update of this machine, not a first-run.

## Install, or update after a new build

```bash
docker compose -f docker-compose.pilot.yml up -d --wait
```

Open http://127.0.0.1:5180. The first person signs up and becomes Admin; **save the Super admin password shown once**.

An update keeps the database, accounts, API keys and mail settings. It first writes a dump to the `w4h_backups` volume (last five kept). If the backup or a migration fails, the new version does not start; go back to the previous images and run the command again. Help / What's New come from the markdown baked into the new `api` image (`/w4h-docs`); the entrypoint imports them into `w4h.docs` on start — no Platform Admin → Refresh Help.

- **Email:** works out of the box through the W4H mail relay; the tester sets up nothing. Each kit carries a `.env` next to `docker-compose.pilot.yml` with `W4H_MAIL_RELAY_URL` and that tester's own `W4H_MAIL_RELAY_TOKEN` (see `kit.env.example`; set up the relay and issue tokens as in `w4h-docs/dev/pilot-mail-relay-runbook.md`). The W4H Gmail password stays on the relay. A Super admin can still save their own SMTP server in Profile → Email, which then takes over.
- **Test signals:** Start test / End test in the top bar.
- **Logs:** Profile → Usage export → Download.

## Do not

- Run `docker compose down -v` or delete the `w4h_*` volumes. That deletes the data.
- Let Docker's disk fill up. The database stops until space is freed, then recovers by itself.
