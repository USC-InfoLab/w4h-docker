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

Set `W4H_RELEASE` to a new value for every release. A changed value is what triggers the backup on update.

`GIT_COMMIT` identifies the w4h-api source commit used to build the API image. It is reported by the API and included in usage exports.

Set `W4H_SIBLINGS` if the package repos are in another folder, and adjust the path to w4h-api in the commands above accordingly.


## Install, or update after a new build

```bash
docker compose -f docker-compose.pilot.yml up -d --wait
```

Open http://127.0.0.1:5180. The first person signs up and becomes Admin; **save the Super admin password shown once**.

An update keeps the database, accounts, API keys and mail settings. It first writes a dump to the `w4h_backups` volume (last five kept). If the backup or a migration fails, the new version does not start; go back to the previous images and run the command again.

- **Email:** works out of the box through the W4H mail relay; the tester sets up nothing. Each kit carries a `.env` next to `docker-compose.pilot.yml` with `W4H_MAIL_RELAY_URL` and that tester's own `W4H_MAIL_RELAY_TOKEN` (see `kit.env.example`; set up the relay and issue tokens as in `w4h-docs/dev/pilot-mail-relay-runbook.md`). The W4H Gmail password stays on the relay. A Super admin can still save their own SMTP server in Profile → Email, which then takes over.
- **Test signals:** Start test / End test in the top bar.
- **Logs:** Profile → Usage export → Download.

## Do not

- Run `docker compose down -v` or delete the `w4h_*` volumes. That deletes the data.
- Let Docker's disk fill up. The database stops until space is freed, then recovers by itself.
