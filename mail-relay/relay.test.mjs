// node --test relay.test.mjs — runs the relay in-process against a fake SMTP transport.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import { execFileSync } from 'node:child_process';

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'relay-'));
process.env.RELAY_TOKENS_FILE = path.join(dir, 'tokens.json');
process.env.ALLOWED_RECIPIENT_DOMAINS = 'usc.edu';
process.env.ALLOWED_RECIPIENTS = 'team@w4h.example';
process.env.PER_TOKEN_DAILY_LIMIT = '3';
process.env.GLOBAL_DAILY_LIMIT = '5';
process.env.SMTP_USER = 'w4h.pilot@gmail.com';
process.env.MAIL_FROM = 'W4H Pilot <w4h.pilot@gmail.com>';

const relay = await import('./relay.mjs');
const sent = [];
let smtpFails = false;
relay.setTransporterForTests({
  async sendMail(msg) {
    if (smtpFails) throw Object.assign(new Error('boom'), { code: 'EAUTH' });
    sent.push(msg);
    return { messageId: `<m${sent.length}@test>` };
  },
});

const cli = (...args) => execFileSync('node', [new URL('./tokens.mjs', import.meta.url).pathname, ...args], {
  env: process.env,
}).toString();

let server;
let base;
let tokenA;
let tokenB;
const logs = [];
const origLog = console.log;

before(async () => {
  tokenA = /W4H_MAIL_RELAY_TOKEN=(\S+)/.exec(cli('issue', 'Tester A'))[1];
  tokenB = /W4H_MAIL_RELAY_TOKEN=(\S+)/.exec(cli('issue', 'Tester B'))[1];
  console.log = (line) => logs.push(String(line));
  server = http.createServer((req, res) => relay.handle(req, res));
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  base = `http://127.0.0.1:${server.address().port}`;
});

after(() => {
  console.log = origLog;
  server.close();
});

async function post(body, token = tokenA, raw = null) {
  const res = await fetch(`${base}/v1/send`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) },
    body: raw ?? JSON.stringify(body),
  });
  return { status: res.status, body: await res.json() };
}

const ok = { to: 'pi@usc.edu', subject: 'Your W4H sign-in code', text: 'Code 123456' };

test('health', async () => {
  const r = await fetch(`${base}/healthz`);
  assert.equal(r.status, 200);
});

// w4h-api relayEndpoint() (lib/mailer.js) posts to <W4H_MAIL_RELAY_URL>/v1/send unless the
// URL path ends in /exec (Apps Script) or already in /v1/send.
test('POST to /, /exec or /v1/send/extra is 404 and sends nothing', async () => {
  const before = sent.length;
  try {
    for (const p of ['/', '/exec', '/v1/send/extra']) {
      const r = await fetch(`${base}${p}`, {
        method: 'POST',
        headers: { 'content-type': 'application/json', authorization: `Bearer ${tokenA}` },
        body: JSON.stringify(ok),
      });
      assert.equal(r.status, 404, p);
    }
    assert.equal(sent.length, before);
  } finally {
    relay.resetUsageForTests(); // a regression here must not eat the daily caps the later tests check
  }
});

test('token file stores hashes only', () => {
  const file = fs.readFileSync(process.env.RELAY_TOKENS_FILE, 'utf8');
  assert.ok(!file.includes(tokenA.split('_')[2]));
  assert.equal((fs.statSync(process.env.RELAY_TOKENS_FILE).mode & 0o777).toString(8), '600');
});

test('rejects missing, malformed and wrong tokens', async () => {
  assert.equal((await post(ok, null)).status, 401);
  assert.equal((await post(ok, 'nope')).status, 401);
  const [p, id] = tokenA.split('_');
  assert.equal((await post(ok, `${p}_${id}_${'x'.repeat(43)}`)).status, 401);
});

test('sends from the W4H address with attachments, never from the caller', async () => {
  const r = await post({
    ...ok,
    from: 'evil@attacker.test',
    reply_to: 'owner@usc.edu',
    attachments: [{ filename: 'w4h-usage.csv', content_type: 'text/csv; charset=utf-8', content_base64: Buffer.from('a,b\n1,2\n').toString('base64') }],
  });
  assert.equal(r.status, 202);
  const m = sent.at(-1);
  assert.equal(m.from, 'W4H Pilot <w4h.pilot@gmail.com>');
  assert.equal(m.replyTo, 'owner@usc.edu');
  assert.equal(m.attachments[0].content.toString(), 'a,b\n1,2\n');
  assert.match(m.headers['X-W4H-Install'], /^[a-f0-9]{8}$/);
});

test('recipient allowlist: domain, subdomain, single address', async () => {
  assert.equal((await post({ ...ok, to: 'x@gmail.com' })).status, 403);
  assert.equal((await post({ ...ok, to: 'x@usc.edu.evil.com' })).status, 403);
  assert.equal((await post({ ...ok, to: ['pi@usc.edu', 'x@gmail.com'] })).status, 403);
  assert.equal((await post({ ...ok, to: 'team@w4h.example' })).status, 202);
});

test('header injection and bad input are refused', async () => {
  assert.equal((await post({ ...ok, subject: 'Hi\r\nBcc: a@b.c' })).status, 400);
  assert.equal((await post({ ...ok, reply_to: 'a@usc.edu\r\nBcc: x@y.z' })).status, 400);
  assert.equal((await post({ ...ok, attachments: [{ filename: '../../etc/passwd', content_base64: '' }] })).status, 400);
  assert.equal((await post({ ...ok, text: undefined })).status, 400);
  assert.equal((await post(null, tokenA, '{not json')).status, 400);
});

test('per-token daily cap, and other tokens keep working', async () => {
  // Tester A already sent 2 of 3.
  assert.equal((await post({ ...ok, to: 'lab@med.usc.edu' })).status, 202);
  assert.equal((await post(ok)).status, 429);
  assert.equal((await post(ok, tokenB)).status, 202);
});

test('global daily cap', async () => {
  // Global 5: A=3, B=1 so far.
  assert.equal((await post(ok, tokenB)).status, 202);
  assert.equal((await post(ok, tokenB)).status, 429);
});

test('SMTP failure is a 502 without leaking details', async () => {
  relay.resetUsageForTests();
  smtpFails = true;
  const r = await post(ok, tokenB);
  smtpFails = false;
  assert.equal(r.status, 502);
  assert.ok(!JSON.stringify(r.body).includes('EAUTH'));
});

test('revoke takes effect without restart', async () => {
  const id = tokenB.split('_')[1];
  cli('revoke', id);
  assert.equal((await post(ok, tokenB)).status, 401);
  assert.equal((await post(ok, tokenA)).status, 202);
});

test('oversized body is 413', async () => {
  const big = Buffer.alloc(9 * 1024 * 1024, 97).toString('base64');
  const r = await fetch(`${base}/v1/send`, {
    method: 'POST',
    headers: { authorization: `Bearer ${tokenA}`, 'content-type': 'application/json' },
    body: JSON.stringify({ ...ok, attachments: [{ filename: 'big.csv', content_base64: big }] }),
  }).catch((e) => ({ status: 'reset', e }));
  assert.ok(r.status === 413 || r.status === 'reset');
});

test('logs never contain subjects, bodies or codes', () => {
  const all = logs.join('\n');
  assert.ok(logs.length > 5);
  assert.ok(!all.includes('123456'));
  assert.ok(!all.includes('sign-in code'));
  assert.ok(!all.includes('pi@usc.edu'));
});

test('token in the body works (same contract as the Apps Script relay)', async () => {
  relay.resetUsageForTests();
  const r = await post({ ...ok, token: tokenA }, null);
  assert.equal(r.status, 202);
});

test('per-tester extra_allowed, with or without a leading @', async () => {
  const file = process.env.RELAY_TOKENS_FILE;
  const data = JSON.parse(fs.readFileSync(file, 'utf8'));
  const id = tokenA.split('_')[1];
  data.tokens.find((t) => t.id === id).extra_allowed = 'collab@ucla.edu, @stanford.edu';
  fs.writeFileSync(file, JSON.stringify(data));
  const t = new Date(Date.now() + 2000);
  fs.utimesSync(file, t, t);
  relay.resetUsageForTests();
  assert.equal((await post({ ...ok, to: 'collab@ucla.edu' })).status, 202);
  assert.equal((await post({ ...ok, to: 'prof@stanford.edu' })).status, 202);
  assert.equal((await post({ ...ok, to: 'other@ucla.edu' })).status, 403);
});
