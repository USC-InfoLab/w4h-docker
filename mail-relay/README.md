# W4H mail relay

**Two ways to run it, same contract:**

- **Apps Script (default, free):** code, tests and the clasp update procedure in `w4h-api/apps-script/mail-relay/`. A Google Apps Script web app inside the W4H Gmail account, with a Google Sheet for testers, allowed recipients and the log. No server, no card, and no Gmail password at all. Limit: 100 recipients a day on a consumer Gmail account. Setup and day-to-day steps: `w4h-docs/dev/pilot-mail-relay-runbook.md`. Its token rules, allowlist and limits are the same as below, managed in the Sheet instead of env vars and `tokens.json`.
- **This container:** for more volume or university hosting. Described below.

Both accept the token in the `Authorization` header or as `token` in the JSON body (the API sends both).

## Container relay

Pilot installs send email through this relay so that **only the W4H team holds the Gmail app password** (ADR-031 §7). Each install gets its own relay token, which can only ask the relay to send mail:

- always **from** the W4H Gmail address;
- only **to** allowed domains (`ALLOWED_RECIPIENT_DOMAINS`, default `usc.edu`) or listed addresses (`ALLOWED_RECIPIENTS`, for example the W4H team mailbox that receives usage logs);
- up to `PER_TOKEN_DAILY_LIMIT` recipients a day per install (default 100), and `GLOBAL_DAILY_LIMIT` in total (default 450, under Gmail's ~500/day);
- messages up to 8 MB, at most 5 attachments and 10 recipients.

Logs hold metadata only (install id, recipient domains, outcome). Subjects and bodies are never logged: sign-in codes and invitation links pass through here.

## Run it (W4H team)

1. Create the Gmail account (for example `w4h.pilot@gmail.com`), turn on 2-Step Verification, and make an **app password**.
2. Host the container behind **HTTPS** (Cloud Run, or any server with a TLS proxy). Keep `/data` on a persistent volume: it holds `tokens.json`.

   ```
   docker build -t w4h-mail-relay .
   docker run -d --name w4h-mail-relay -p 127.0.0.1:8080:8080 \
     -v w4h_relay_data:/data --env-file relay.env w4h-mail-relay
   ```

   `relay.env` follows `.env.example`. Prefer `SMTP_PASS_FILE` pointing at a mounted secret over `SMTP_PASS`.
3. Issue one token per tester and put the printed line in that tester's kit `.env`:

   ```
   docker exec w4h-mail-relay node tokens.mjs issue "Dr. Rivera, Keck"
   docker exec w4h-mail-relay node tokens.mjs list
   docker exec w4h-mail-relay node tokens.mjs revoke <id>
   ```

   Issuing and revoking take effect on the next request; no restart.

## Contract

`POST /v1/send` with `Authorization: Bearer w4hmr_<id>_<secret>` (or `token` in the body) and JSON
`{ to, subject, text?, html?, reply_to?, attachments?: [{ filename, content_type, content_base64 }] }`.
Answers `202 { ok, message_id }`, or `400` / `401` / `403` / `413` / `429` / `502` with `{ error }`. `GET /healthz` for health checks.

The API also sends `request_id`, one per message. The Apps Script relay uses it to answer a repeated request without sending again, and the API retries a lost answer from it once. This container ignores `request_id`, so the API never retries it.

The W4H API picks the endpoint from the path of `W4H_MAIL_RELAY_URL` (w4h-api `relayEndpoint()`): a path ending in `/exec` (the Apps Script relay) or `/v1/send` is posted to as given, and any other gets `/v1/send` added. So a kit's `W4H_MAIL_RELAY_URL` for this relay is its base address, and this relay must not be served at a path ending in `/exec`.

Per-tester extra recipients: add `"extra_allowed": "collab@ucla.edu, @stanford.edu"` to that tester's entry in `tokens.json`.

Tests: `npm install && npm test` (uses a fake transport; sends nothing).
