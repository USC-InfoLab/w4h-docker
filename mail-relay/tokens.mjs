#!/usr/bin/env node
/**
 * Issue, list and revoke relay tokens. One token per pilot install (tester).
 *   node tokens.mjs issue "Dr. Rivera, Keck lab"   -> prints the token once
 *   node tokens.mjs list
 *   node tokens.mjs revoke <id>
 * Uses RELAY_TOKENS_FILE (default /data/tokens.json). Stores only sha256 of each secret.
 */
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

const file = process.env.RELAY_TOKENS_FILE || '/data/tokens.json';

function read() {
  try {
    return JSON.parse(fs.readFileSync(file, 'utf8'));
  } catch {
    return { tokens: [] };
  }
}

function write(data) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const tmp = `${file}.tmp`;
  fs.writeFileSync(tmp, `${JSON.stringify(data, null, 2)}\n`, { mode: 0o600 });
  fs.renameSync(tmp, file);
}

const [cmd, arg, limit] = process.argv.slice(2);
const data = read();

if (cmd === 'issue') {
  const name = String(arg || '').trim();
  if (!name) {
    console.error('Usage: node tokens.mjs issue "<who this is for>" [daily_limit]');
    process.exit(2);
  }
  let id;
  do id = crypto.randomBytes(4).toString('hex'); while (data.tokens.some((t) => t.id === id));
  const secret = crypto.randomBytes(32).toString('base64url');
  data.tokens.push({
    id,
    name,
    sha256: crypto.createHash('sha256').update(secret).digest('hex'),
    created_at: new Date().toISOString(),
    revoked_at: null,
    ...(Number(limit) > 0 ? { daily_limit: Number(limit) } : {}),
  });
  write(data);
  console.log(`Issued ${id} for ${name}. Put this line in that tester's kit .env (shown once):\n`);
  console.log(`W4H_MAIL_RELAY_TOKEN=w4hmr_${id}_${secret}`);
} else if (cmd === 'list') {
  for (const t of data.tokens) {
    console.log(`${t.id}  ${t.revoked_at ? 'REVOKED' : 'active '}  ${t.created_at.slice(0, 10)}  ${t.name}`);
  }
} else if (cmd === 'revoke') {
  const t = data.tokens.find((row) => row.id === arg);
  if (!t) {
    console.error(`No token ${arg}`);
    process.exit(1);
  }
  t.revoked_at = new Date().toISOString();
  write(data);
  console.log(`Revoked ${t.id} (${t.name}). Takes effect on the next request.`);
} else {
  console.error('Usage: node tokens.mjs issue "<name>" [daily_limit] | list | revoke <id>');
  process.exit(2);
}
