/**
 * W4H mail relay (ADR-031 §7, amended): the only place the W4H Gmail app password lives.
 * Pilot installs send mail here with their own revocable token; the relay sends it from
 * the W4H address. Testers never hold the Gmail credential.
 *
 * Limits: recipient allowlist, per-token and global daily caps, message size. Logs
 * metadata only (token id, recipient domains, size, outcome), never subjects or bodies:
 * sign-in codes and invitation links pass through here.
 */
import http from 'node:http';
import crypto from 'node:crypto';
import fs from 'node:fs';
import nodemailer from 'nodemailer';

const env = process.env;
const num = (v, d) => (Number.isFinite(Number(v)) && Number(v) > 0 ? Number(v) : d);
// "@ucla.edu" and "ucla.edu" both mean the domain; "a@ucla.edu" is one address.
const list = (v) => String(v || '').split(/[\s,;]+/).map((s) => s.trim().toLowerCase().replace(/^@/, '')).filter(Boolean);

export const config = {
  port: num(env.RELAY_PORT, 8080),
  tokensFile: env.RELAY_TOKENS_FILE || '/data/tokens.json',
  smtp: {
    host: env.SMTP_HOST || 'smtp.gmail.com',
    port: num(env.SMTP_PORT, 587),
    user: env.SMTP_USER || '',
    pass: env.SMTP_PASS_FILE ? fs.readFileSync(env.SMTP_PASS_FILE, 'utf8').trim() : (env.SMTP_PASS || ''),
  },
  from: env.MAIL_FROM || (env.SMTP_USER ? `W4H <${env.SMTP_USER}>` : ''),
  allowedDomains: list(env.ALLOWED_RECIPIENT_DOMAINS ?? 'usc.edu'),
  allowedRecipients: list(env.ALLOWED_RECIPIENTS),
  perTokenDaily: num(env.PER_TOKEN_DAILY_LIMIT, 100),
  // Consumer Gmail allows about 500 recipients a day; stay under it.
  globalDaily: num(env.GLOBAL_DAILY_LIMIT, 450),
  maxBodyBytes: num(env.MAX_BODY_BYTES, 8 * 1024 * 1024),
  maxRecipients: num(env.MAX_RECIPIENTS, 10),
};

// ---------------------------------------------------------------------------
// Tokens: `w4hmr_<id>_<secret>`. The file stores sha256(secret) only and is re-read
// when it changes, so issuing or revoking takes effect without a restart.
// ---------------------------------------------------------------------------
let tokenCache = { mtimeMs: -1, byId: new Map() };

function loadTokens() {
  let stat;
  try {
    stat = fs.statSync(config.tokensFile);
  } catch {
    tokenCache = { mtimeMs: -1, byId: new Map() };
    return tokenCache.byId;
  }
  if (stat.mtimeMs !== tokenCache.mtimeMs) {
    const data = JSON.parse(fs.readFileSync(config.tokensFile, 'utf8') || '{}');
    tokenCache = {
      mtimeMs: stat.mtimeMs,
      byId: new Map((data.tokens || []).map((t) => [t.id, t])),
    };
  }
  return tokenCache.byId;
}

export function hashSecret(secret) {
  return crypto.createHash('sha256').update(secret).digest('hex');
}

/** Token from `Authorization: Bearer …` or, as the Apps Script relay needs, the body's `token`. */
export function authenticate(header, bodyToken = '') {
  const raw = String(header || '').trim().replace(/^Bearer\s+/i, '') || String(bodyToken || '').trim();
  const m = /^w4hmr_([a-z0-9]{8})_([A-Za-z0-9_-]{32,})$/.exec(raw);
  if (!m) return null;
  const row = loadTokens().get(m[1]);
  if (!row || row.revoked_at) return null;
  const a = Buffer.from(hashSecret(m[2]), 'hex');
  const b = Buffer.from(String(row.sha256 || ''), 'hex');
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return null;
  return row;
}

// ---------------------------------------------------------------------------
// Daily counters (UTC day, in memory). A restart resets them; Gmail's own cap still holds.
// ---------------------------------------------------------------------------
const usage = { day: '', global: 0, byToken: new Map() };

function today() {
  return new Date().toISOString().slice(0, 10);
}

function roll() {
  const d = today();
  if (usage.day !== d) {
    usage.day = d;
    usage.global = 0;
    usage.byToken.clear();
  }
}

export function resetUsageForTests() {
  usage.day = '';
}

// ---------------------------------------------------------------------------
// Validation
// ---------------------------------------------------------------------------
const EMAIL_RE = /^[^\s@<>(),;:"\\]+@([a-z0-9-]+(\.[a-z0-9-]+)+)$/i;
const NO_CRLF = /^[^\r\n]*$/;

function fail(status, error) {
  return { ok: false, status, error };
}

export function validateMessage(body, token = {}) {
  if (!body || typeof body !== 'object') return fail(400, 'JSON body required');
  const to = (Array.isArray(body.to) ? body.to : [body.to]).map((s) => String(s || '').trim()).filter(Boolean);
  if (!to.length) return fail(400, 'to is required');
  if (to.length > config.maxRecipients) return fail(400, `At most ${config.maxRecipients} recipients`);
  for (const addr of to) {
    const m = EMAIL_RE.exec(addr);
    if (!m) return fail(400, 'Invalid recipient address');
    const domain = m[1].toLowerCase();
    // Per-install extras (tokens.json `extra_allowed`): addresses or domains for that tester only.
    const extra = list(Array.isArray(token.extra_allowed) ? token.extra_allowed.join(',') : token.extra_allowed);
    const addresses = [...config.allowedRecipients, ...extra].filter((e) => e.includes('@'));
    const domains = [...config.allowedDomains, ...extra].filter((e) => !e.includes('@'));
    const allowed = addresses.includes(addr.toLowerCase())
      || domains.some((d) => domain === d || domain.endsWith(`.${d}`));
    if (!allowed) return fail(403, `Recipient domain ${domain} is not allowed by this relay`);
  }
  const subject = String(body.subject || '').trim();
  if (!subject || subject.length > 300 || !NO_CRLF.test(subject)) return fail(400, 'subject is required (one line, at most 300 characters)');
  if (!body.text && !body.html) return fail(400, 'text or html is required');
  const replyTo = body.reply_to ? String(body.reply_to).trim() : '';
  if (replyTo && (!EMAIL_RE.test(replyTo) || !NO_CRLF.test(replyTo))) return fail(400, 'Invalid reply_to');

  const attachments = [];
  for (const a of Array.isArray(body.attachments) ? body.attachments.slice(0, 5) : []) {
    const filename = String(a?.filename || '').trim();
    if (!filename || filename.length > 200 || !/^[\w.\- ]+$/.test(filename)) return fail(400, 'Invalid attachment filename');
    const contentType = String(a?.content_type || 'application/octet-stream');
    if (!/^[\w.+-]+\/[\w.+-]+(;\s*charset=[\w-]+)?$/i.test(contentType)) return fail(400, 'Invalid attachment content_type');
    attachments.push({ filename, contentType, content: Buffer.from(String(a?.content_base64 || ''), 'base64') });
  }

  return {
    ok: true,
    message: {
      to,
      subject,
      text: body.text ? String(body.text) : undefined,
      html: body.html ? String(body.html) : undefined,
      replyTo: replyTo || undefined,
      attachments,
    },
  };
}

// ---------------------------------------------------------------------------
// HTTP
// ---------------------------------------------------------------------------
let transporter = null;
export function setTransporterForTests(t) {
  transporter = t;
}

function getTransporter() {
  if (!transporter) {
    transporter = nodemailer.createTransport({
      host: config.smtp.host,
      port: config.smtp.port,
      secure: config.smtp.port === 465,
      requireTLS: config.smtp.port === 587,
      auth: { user: config.smtp.user, pass: config.smtp.pass },
    });
  }
  return transporter;
}

function log(fields) {
  console.log(JSON.stringify({ ts: new Date().toISOString(), ...fields }));
}

function send(res, status, payload) {
  res.writeHead(status, { 'content-type': 'application/json', 'cache-control': 'no-store' });
  res.end(JSON.stringify(payload));
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on('data', (c) => {
      size += c.length;
      if (size > config.maxBodyBytes) {
        reject(Object.assign(new Error('Message too large'), { status: 413 }));
        req.destroy();
        return;
      }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

export async function handle(req, res) {
  const url = new URL(req.url, 'http://relay');
  if (req.method === 'GET' && url.pathname === '/healthz') {
    return send(res, 200, { ok: true });
  }
  if (req.method !== 'POST' || url.pathname !== '/v1/send') {
    return send(res, 404, { error: 'Not found' });
  }

  // Reject a request with no token at all before reading its body.
  if (!req.headers.authorization && !String(req.headers['content-type'] || '').includes('json')) {
    log({ event: 'send', outcome: 'unauthorized' });
    return send(res, 401, { error: 'Invalid or revoked relay token' });
  }

  let body;
  try {
    const raw = await readBody(req);
    body = JSON.parse(raw.toString('utf8') || '{}');
  } catch (e) {
    log({ event: 'send', outcome: e.status === 413 ? 'too_large' : 'bad_json' });
    return send(res, e.status || 400, { error: e.status === 413 ? 'Message too large' : 'Body must be JSON' });
  }

  const token = authenticate(req.headers.authorization, body?.token);
  if (!token) {
    log({ event: 'send', outcome: 'unauthorized' });
    return send(res, 401, { error: 'Invalid or revoked relay token' });
  }

  const v = validateMessage(body, token);
  if (!v.ok) {
    log({ event: 'send', token_id: token.id, outcome: 'rejected', status: v.status });
    return send(res, v.status, { error: v.error });
  }

  roll();
  const n = v.message.to.length;
  const used = usage.byToken.get(token.id) || 0;
  const tokenLimit = num(token.daily_limit, config.perTokenDaily);
  if (used + n > tokenLimit || usage.global + n > config.globalDaily) {
    log({ event: 'send', token_id: token.id, outcome: 'rate_limited' });
    return send(res, 429, { error: 'Daily email limit reached for this installation; try again tomorrow' });
  }

  try {
    const info = await getTransporter().sendMail({
      from: config.from,
      to: v.message.to,
      subject: v.message.subject,
      text: v.message.text,
      html: v.message.html,
      replyTo: v.message.replyTo,
      attachments: v.message.attachments.length ? v.message.attachments : undefined,
      headers: { 'X-W4H-Install': token.id },
    });
    usage.byToken.set(token.id, used + n);
    usage.global += n;
    log({
      event: 'send',
      token_id: token.id,
      outcome: 'sent',
      recipients: n,
      domains: [...new Set(v.message.to.map((a) => a.split('@')[1].toLowerCase()))],
      attachments: v.message.attachments.length,
    });
    return send(res, 202, { ok: true, message_id: info?.messageId || null });
  } catch (e) {
    log({ event: 'send', token_id: token.id, outcome: 'smtp_error', code: e?.code || null });
    return send(res, 502, { error: 'The relay could not send the message' });
  }
}

export function start() {
  if (!config.smtp.user || !config.smtp.pass || !config.from) {
    console.error('SMTP_USER, SMTP_PASS (or SMTP_PASS_FILE) and MAIL_FROM are required');
    process.exit(1);
  }
  const server = http.createServer((req, res) => {
    handle(req, res).catch((e) => {
      log({ event: 'error', message: e?.message || String(e) });
      if (!res.headersSent) send(res, 500, { error: 'Internal error' });
    });
  });
  server.listen(config.port, () => log({ event: 'listening', port: config.port }));
  return server;
}

if (import.meta.url === `file://${process.argv[1]}`) start();
