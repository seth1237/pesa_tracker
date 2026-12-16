const http = require('node:http');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { Pool } = require('pg');
const { handlePartners } = require('./partners');
const { handleRooms } = require('./rooms');
const { smtpConfigured } = require('./mail');

/** Load KEY=VALUE lines from a .env file without adding a dependency. */
function loadEnvFile(file) {
  if (!fs.existsSync(file)) return;
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith('#')) continue;
    const i = trimmed.indexOf('=');
    if (i <= 0) continue;
    const key = trimmed.slice(0, i).trim();
    let val = trimmed.slice(i + 1).trim();
    if (
      (val.startsWith('"') && val.endsWith('"')) ||
      (val.startsWith("'") && val.endsWith("'"))
    ) {
      val = val.slice(1, -1);
    }
    // Fill missing OR empty values so PM2's empty SMTP_* placeholders
    // do not block reading the real .env after restart.
    const cur = process.env[key];
    if (cur === undefined || cur === '') process.env[key] = val;
  }
}

loadEnvFile(path.join(__dirname, '..', '.env'));
loadEnvFile(path.join(__dirname, '.env'));

const COLS = ['id', 'type', 'amount', 'fee', 'balance', 'party', 'category', 'time', 'updated_at'];
// Session lifetime: ~10 years so the phone stays signed in.
const SESSION_MS = 10 * 365 * 24 * 60 * 60 * 1000;
const RELEASES_DIR = path.join(__dirname, 'releases');
const VERSION_FILE = path.join(RELEASES_DIR, 'version.json');

function readAppVersion() {
  if (!fs.existsSync(VERSION_FILE)) return null;
  try {
    return JSON.parse(fs.readFileSync(VERSION_FILE, 'utf8'));
  } catch {
    return null;
  }
}

function contentTypeFor(file) {
  if (file.endsWith('.apk')) return 'application/vnd.android.package-archive';
  if (file.endsWith('.json')) return 'application/json';
  return 'application/octet-stream';
}

function hashPassword(password, salt = crypto.randomBytes(16).toString('hex')) {
  const password_hash = crypto.scryptSync(password, salt, 64).toString('hex');
  return { password_hash, password_salt: salt };
}

function checkPassword(password, salt, expectedHex) {
  const got = crypto.scryptSync(password, salt, 64);
  const expected = Buffer.from(expectedHex, 'hex');
  if (got.length !== expected.length) return false;
  return crypto.timingSafeEqual(got, expected);
}

function newToken() {
  return crypto.randomBytes(32).toString('hex');
}

function readJson(req, limit = 2e6) {
  return (async () => {
    const chunks = [];
    let size = 0;
    for await (const chunk of req) {
      size += chunk.length;
      if (size > limit) {
        const err = new Error('too large');
        err.status = 413;
        throw err;
      }
      chunks.push(chunk);
    }
    try {
      return JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}');
    } catch {
      const err = new Error('bad json');
      err.status = 400;
      throw err;
    }
  })();
}

async function syncForUser(pool, userId, since, changes) {
  const db = await pool.connect();
  try {
    await db.query('BEGIN');
    await db.query('SELECT pg_advisory_xact_lock(1)');
    for (const c of changes) {
      await db.query(
        `INSERT INTO tx (${COLS.join()}, user_id, seq)
         VALUES (${COLS.map((_, i) => '$' + (i + 1)).join()}, $${COLS.length + 1}, nextval('tx_seq'))
         ON CONFLICT (id) DO UPDATE SET
           ${COLS.slice(1).map((c) => `${c} = excluded.${c}`).join()},
           user_id = COALESCE(tx.user_id, excluded.user_id),
           seq = excluded.seq
         WHERE excluded.updated_at > tx.updated_at
           AND (tx.user_id IS NULL OR tx.user_id = excluded.user_id)`,
        [...COLS.map((k) => c[k] ?? null), userId],
      );
    }
    const { rows } = await db.query(
      `SELECT ${COLS.join()}, seq FROM tx
       WHERE seq > $1 AND user_id = $2
       ORDER BY seq`,
      [since, userId],
    );
    await db.query('COMMIT');
    let seq = since;
    const out = rows.map(({ seq: s, ...row }) => {
      seq = Number(s);
      for (const k of ['amount', 'fee', 'balance', 'time', 'updated_at']) {
        if (row[k] !== null) row[k] = Number(row[k]);
      }
      return row;
    });
    return { seq, changes: out };
  } catch (e) {
    await db.query('ROLLBACK');
    throw e;
  } finally {
    db.release();
  }
}

/** Legacy single-token sync (no user isolation) — used by older installs / tests. */
async function syncLegacy(pool, since, changes) {
  const db = await pool.connect();
  try {
    await db.query('BEGIN');
    await db.query('SELECT pg_advisory_xact_lock(1)');
    for (const c of changes) {
      await db.query(
        `INSERT INTO tx (${COLS.join()}, seq)
         VALUES (${COLS.map((_, i) => '$' + (i + 1)).join()}, nextval('tx_seq'))
         ON CONFLICT (id) DO UPDATE SET
           ${COLS.slice(1).map((c) => `${c} = excluded.${c}`).join()},
           seq = excluded.seq
         WHERE excluded.updated_at > tx.updated_at`,
        COLS.map((k) => c[k] ?? null),
      );
    }
    const { rows } = await db.query(
      `SELECT ${COLS.join()}, seq FROM tx WHERE seq > $1 ORDER BY seq`,
      [since],
    );
    await db.query('COMMIT');
    let seq = since;
    const out = rows.map(({ seq: s, ...row }) => {
      seq = Number(s);
      for (const k of ['amount', 'fee', 'balance', 'time', 'updated_at']) {
        if (row[k] !== null) row[k] = Number(row[k]);
      }
      return row;
    });
    return { seq, changes: out };
  } catch (e) {
    await db.query('ROLLBACK');
    throw e;
  } finally {
    db.release();
  }
}

function createServer(pool, legacyToken) {
  const legacyDigest = legacyToken
    ? crypto.createHash('sha256').update(`Bearer ${legacyToken}`).digest()
    : null;

  async function resolveAuth(header) {
    const raw = header ?? '';
    if (legacyDigest) {
      const got = crypto.createHash('sha256').update(raw).digest();
      if (got.length === legacyDigest.length && crypto.timingSafeEqual(got, legacyDigest)) {
        return { kind: 'legacy' };
      }
    }
    const m = /^Bearer\s+(.+)$/i.exec(raw);
    if (!m) return null;
    const token = m[1].trim();
    const { rows } = await pool.query(
      `SELECT s.token, s.user_id, u.email
       FROM sessions s JOIN users u ON u.id = s.user_id
       WHERE s.token = $1 AND s.expires_at > now()`,
      [token],
    );
    if (!rows.length) return null;
    return { kind: 'user', userId: rows[0].user_id, email: rows[0].email, token };
  }

  async function issueSession(userId) {
    const token = newToken();
    const expires = new Date(Date.now() + SESSION_MS);
    await pool.query(
      `INSERT INTO sessions (token, user_id, expires_at) VALUES ($1, $2, $3)`,
      [token, userId, expires],
    );
    return { token, expires_at: expires.toISOString() };
  }

  return http.createServer(async (req, res) => {
    const send = (code, body) => {
      res.writeHead(code, {
        'content-type': 'application/json',
        'access-control-allow-origin': '*',
        'access-control-allow-headers': 'authorization, content-type',
        'access-control-allow-methods': 'GET, POST, PATCH, DELETE, OPTIONS',
      });
      res.end(JSON.stringify(body));
    };

    if (req.method === 'OPTIONS') {
      res.writeHead(204, {
        'access-control-allow-origin': '*',
        'access-control-allow-headers': 'authorization, content-type',
        'access-control-allow-methods': 'GET, POST, PATCH, DELETE, OPTIONS',
      });
      return res.end();
    }

    const url = (req.url || '').split('?')[0];

    if (req.method === 'GET' && url === '/health') {
      const ver = readAppVersion();
      return send(200, {
        ok: true,
        appVersion: ver?.version ?? null,
        appVersionCode: ver?.versionCode ?? null,
        smtpConfigured: smtpConfigured(),
      });
    }

    if (req.method === 'GET' && url === '/app/version') {
      const ver = readAppVersion();
      if (!ver) return send(404, { error: 'no release published' });
      return send(200, ver);
    }

    if (req.method === 'GET' && url.startsWith('/app/download/')) {
      const name = path.basename(url.slice('/app/download/'.length));
      if (!name || name !== path.basename(name) || name.includes('..')) {
        return send(400, { error: 'bad file' });
      }
      const filePath = path.join(RELEASES_DIR, name);
      if (!filePath.startsWith(RELEASES_DIR) || !fs.existsSync(filePath)) {
        return send(404, { error: 'not found' });
      }
      const stat = fs.statSync(filePath);
      res.writeHead(200, {
        'content-type': contentTypeFor(name),
        'content-length': stat.size,
        'content-disposition': `attachment; filename="${name}"`,
        'access-control-allow-origin': '*',
        'cache-control': 'public, max-age=300',
      });
      fs.createReadStream(filePath).pipe(res);
      return;
    }

    try {
      if (req.method === 'POST' && url === '/auth/register') {
        const body = await readJson(req);
        const email = String(body.email || '').trim().toLowerCase();
        const password = String(body.password || '');
        if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
          return send(400, { error: 'Enter a valid email.' });
        }
        if (password.length < 8) {
          return send(400, { error: 'Password must be at least 8 characters.' });
        }
        const { password_hash, password_salt } = hashPassword(password);
        let userId;
        try {
          const { rows } = await pool.query(
            `INSERT INTO users (email, password_hash, password_salt)
             VALUES ($1, $2, $3) RETURNING id, email`,
            [email, password_hash, password_salt],
          );
          userId = rows[0].id;
        } catch (e) {
          if (e.code === '23505') return send(409, { error: 'An account with that email already exists.' });
          throw e;
        }
        const session = await issueSession(userId);
        return send(201, { email, ...session });
      }

      if (req.method === 'POST' && url === '/auth/login') {
        const body = await readJson(req);
        const email = String(body.email || '').trim().toLowerCase();
        const password = String(body.password || '');
        const { rows } = await pool.query(
          `SELECT id, email, password_hash, password_salt FROM users WHERE email = $1`,
          [email],
        );
        if (!rows.length || !checkPassword(password, rows[0].password_salt, rows[0].password_hash)) {
          return send(401, { error: 'Wrong email or password.' });
        }
        const session = await issueSession(rows[0].id);
        return send(200, { email: rows[0].email, ...session });
      }

      if (req.method === 'POST' && url === '/auth/logout') {
        const auth = await resolveAuth(req.headers.authorization);
        if (auth?.kind === 'user') {
          await pool.query(`DELETE FROM sessions WHERE token = $1`, [auth.token]);
        }
        return send(200, { ok: true });
      }

      if (req.method === 'POST' && url === '/sync') {
        const auth = await resolveAuth(req.headers.authorization);
        if (!auth) return send(401, { error: 'unauthorized' });
        const body = await readJson(req);
        const { since, changes } = body ?? {};
        if (!Number.isSafeInteger(since) || !Array.isArray(changes) || changes.some((c) => !c || typeof c.id !== 'string')) {
          return send(400, { error: 'bad request' });
        }
        if (auth.kind === 'legacy') {
          return send(200, await syncLegacy(pool, since, changes));
        }
        return send(200, await syncForUser(pool, auth.userId, since, changes));
      }

      {
        const auth = await resolveAuth(req.headers.authorization);
        const handled = await handlePartners(req, res, {
          pool,
          auth,
          url,
          send,
          readJson,
        });
        // partners.js returns false only when the path is not under /partners;
        // successful handlers often `return send(...)` (undefined).
        if (handled !== false) return;
      }

      {
        const auth = await resolveAuth(req.headers.authorization);
        const handled = await handleRooms(req, res, {
          pool,
          auth,
          url,
          send,
          readJson,
        });
        if (handled !== false) return;
      }

      return send(404, { error: 'not found' });
    } catch (e) {
      if (e.status) return send(e.status, { error: e.message });
      console.error(e.message);
      send(/^2[23]/.test(e.code ?? '') ? 400 : 500, { error: 'request failed' });
    }
  });
}

const migrate = (pool) => pool.query(fs.readFileSync(path.join(__dirname, 'schema.sql'), 'utf8'));

module.exports = { createServer, migrate, hashPassword, checkPassword };

if (require.main === module) {
  const { DATABASE_URL, SYNC_TOKEN } = process.env;
  const PORT = Number(process.env.PORT || 3010);
  const HOST = process.env.HOST || '127.0.0.1';
  if (!DATABASE_URL) {
    console.error('Set DATABASE_URL in .env (see .env.example).');
    process.exit(1);
  }
  // SYNC_TOKEN is optional legacy fallback; accounts are preferred.
  if (SYNC_TOKEN && SYNC_TOKEN.length < 24) {
    console.error('If set, SYNC_TOKEN must be at least 24 characters.');
    process.exit(1);
  }
  const pool = new Pool({ connectionString: DATABASE_URL });
  migrate(pool)
    .then(() => {
      const server = createServer(pool, SYNC_TOKEN || null);
      server.listen(PORT, HOST, () =>
        console.log(`pesa-api listening on http://${HOST}:${PORT}`),
      );
    })
    .catch((e) => {
      console.error('Failed to start:', e.message);
      process.exit(1);
    });
}
