import dotenv from 'dotenv';
import pkg from 'pg';
import { spawn } from 'child_process';
import { envFilePath } from './lib/env-path.js';

const { Client } = pkg;

// dotenv never throws: an unreadable ./data/.env would otherwise boot as
// "not configured" and send the admin back to the setup wizard.
const loaded = dotenv.config({ path: envFilePath() });
if (loaded.error && loaded.error.code !== 'ENOENT') {
  console.error(`[entrypoint] FATAL: cannot read ${envFilePath()}: ${loaded.error.message}`);
  process.exit(1);
}

function isDbConfigured() {
  return !!(
    process.env.DB_HOST &&
    process.env.DB_PORT &&
    process.env.DB_DATABASE &&
    process.env.DB_USER &&
    process.env.DB_PASSWORD
  );
}

async function waitForDb({ retries = 30, delayMs = 2000 } = {}) {
  for (let attempt = 1; attempt <= retries; attempt++) {
    const client = new Client({
      host: process.env.DB_HOST,
      port: process.env.DB_PORT,
      database: process.env.DB_DATABASE,
      user: process.env.DB_USER,
      password: process.env.DB_PASSWORD,
    });
    try {
      await client.connect();
      await client.query('SELECT 1');
      await client.end();
      console.log(`[entrypoint] Postgres reachable (attempt ${attempt}/${retries})`);
      return;
    } catch (err) {
      console.log(`[entrypoint] Postgres not ready yet (attempt ${attempt}/${retries}): ${err.message}`);
      await client.end().catch(() => {});
      await new Promise((r) => setTimeout(r, delayMs));
    }
  }
  throw new Error('Postgres never became reachable');
}

function startApp() {
  const child = spawn('node', ['app.js'], { stdio: 'inherit' });
  for (const sig of ['SIGTERM', 'SIGINT']) {
    process.on(sig, () => child.kill(sig));
  }
  child.on('exit', (code) => process.exit(code ?? 0));
}

async function main() {
  if (!isDbConfigured()) {
    console.log('[entrypoint] Database not configured — starting API (connect Postgres in the web UI)');
    startApp();
    return;
  }

  await waitForDb();

  const { ensureSchema } = await import('./lib/db-init.js');
  await ensureSchema();
  console.log('[entrypoint] Schema ensured');

  const { importDocs } = await import('./lib/utils/docs.js');
  const docsResult = await importDocs();
  console.log('[entrypoint] Docs imported:', docsResult);

  startApp();
}

main().catch((err) => {
  console.error('[entrypoint] Fatal startup error:', err);
  process.exit(1);
});
