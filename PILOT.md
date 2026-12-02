# W4H pilot package

One computer, its own PostgreSQL 18, everything in images (ADR-031). Needs Docker Desktop with about 15 GB free to build, 8 GB to run, and more for your data.

## Build the images

On the kind of computer that will run them (Mac builds arm64, Windows builds amd64), with the W4H repos side by side:

```
docker compose -f docker-compose.pilot.yml -f docker-compose.pilot.build.yml build
```

Set `W4H_RELEASE` to a new value for every release (`W4H_RELEASE=2026-12-01`, or on Windows PowerShell `$env:W4H_RELEASE="2026-12-01"`). A changed value is what triggers the backup on update. Set `W4H_SIBLINGS` if the package repos are in another folder. The build tags `w4h-db`, `w4h-api` and `w4h-app` as `:pilot` (`W4H_VERSION` changes the tag).

## Ship to testers

Testers don't build. They get one image file and a kit folder.

1. Save the images and note the checksum:

   ```
   docker save w4h-db:pilot w4h-api:pilot w4h-app:pilot | gzip -1 > w4h-pilot-$W4H_RELEASE-amd64.tar.gz
   sha256sum w4h-pilot-$W4H_RELEASE-amd64.tar.gz
   ```

2. One kit folder per tester: `docker-compose.pilot.yml` and a `.env` made from `kit.env.example` with that tester's relay token (`w4h-docs/dev/pilot-mail-relay-runbook.md`, *Add a tester*). Nothing else: a `docker-compose.yml` next to it would be the file a plain `docker compose up` picks.
3. Send the folder, the image file and its checksum by a private channel. The tester's steps are in `w4h-docs/guide/install-on-your-computer.md`.

## Install, or update

On the tester's computer, in the kit folder (on the build computer the images are already there, so skip `docker load`):

```
docker load -i w4h-pilot-<release>-amd64.tar.gz
docker compose -f docker-compose.pilot.yml up -d --wait
```

Open http://127.0.0.1:5180. The first person signs up and becomes Admin; **save the Super admin password shown once**.

An update is the same two commands with the new image file. It keeps the database, accounts, API keys and mail settings. It first writes a dump to the `w4h_backups` volume (last five kept). If the backup or a migration fails, the new version does not start; go back to the previous images and run the command again.

- **Email:** works out of the box through the W4H mail relay; the tester sets up nothing. Each kit carries a `.env` next to `docker-compose.pilot.yml` with `W4H_MAIL_RELAY_URL` and that tester's own `W4H_MAIL_RELAY_TOKEN` (see `kit.env.example`; set up the relay and issue tokens as in `w4h-docs/dev/pilot-mail-relay-runbook.md`). The W4H Gmail password stays on the relay. A Super admin can still save their own SMTP server in Profile → Email, which then takes over.
- **Test signals:** Start test / End test in the top bar.
- **Logs:** Profile → Usage export → Download.

## Do not

- Run `docker compose down -v` or delete the `w4h_*` volumes. That deletes the data.
- Let Docker's disk fill up. The database stops until space is freed, then recovers by itself.
