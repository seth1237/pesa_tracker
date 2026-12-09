const http = require('node:http');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { Pool } = require('pg');

const COLS = ['id', 'type', 'amount', 'fee', 'balance', 'party', 'category', 'time', 'updated_at'];

const UPSERT = `INSERT INTO tx (${COLS.join()}, seq)
  VALUES (${COLS.map((_, i) => '$' + (i + 1)).join()}, nextval('tx_seq'))
  ON CONFLICT (id) DO UPDATE SET ${COLS.slice(1).map((c) => `${c} = excluded.${c}`).join()}, seq = excluded.seq
  WHERE excluded.updated_at > tx.updated_at`;

async function sync(pool, since, changes) {
  const db = await pool.connect();
  try {
    await db.query('BEGIN');
    // One sync at a time, so sequence numbers become visible in order.
    await db.query('SELECT pg_advisory_xact_lock(1)');
    for (const c of changes) await db.query(UPSERT, COLS.map((k) => c[k] ?? null));
    const { rows } = await db.query(`SELECT ${COLS.join()}, seq FROM tx WHERE seq > $1 ORDER BY seq`, [since]);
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

function createServer(pool, token) {
  const digest = (s) => crypto.createHash('sha256').update(s).digest();
  const expected = digest(`Bearer ${token}`);
  return http.createServer(async (req, res) => {
    const send = (code, body) => {
      res.writeHead(code, { 'content-type': 'application/json' });
      res.end(JSON.stringify(body));
    };
    if (req.method !== 'POST' || req.url !== '/sync') return send(404, { error: 'not found' });
    if (!crypto.timingSafeEqual(digest(req.headers.authorization ?? ''), expected)) {
      return send(401, { error: 'unauthorized' });
    }
    try {
      const chunks = [];
      let size = 0;
      for await (const chunk of req) {
        size += chunk.length;
        if (size > 2e6) return send(413, { error: 'too large' });
        chunks.push(chunk);
      }
      let body;
      try {
        body = JSON.parse(Buffer.concat(chunks));
      } catch {
        return send(400, { error: 'bad json' });
      }
      const { since, changes } = body ?? {};
      if (!Number.isSafeInteger(since) || !Array.isArray(changes) || changes.some((c) => !c || typeof c.id !== 'string')) {
        return send(400, { error: 'bad request' });
      }
      send(200, await sync(pool, since, changes));
    } catch (e) {
      console.error(e.message);
      // Class 22/23 are bad data from the client, anything else is our fault.
      send(/^2[23]/.test(e.code ?? '') ? 400 : 500, { error: 'sync failed' });
    }
  });
}

const migrate = (pool) => pool.query(fs.readFileSync(path.join(__dirname, 'schema.sql'), 'utf8'));

module.exports = { createServer, migrate };

if (require.main === module) {
  const { DATABASE_URL, SYNC_TOKEN, PORT = 3000 } = process.env;
  if (!DATABASE_URL || !SYNC_TOKEN || SYNC_TOKEN.length < 24) {
    console.error('Set DATABASE_URL and a SYNC_TOKEN of at least 24 characters.');
    process.exit(1);
  }
  const pool = new Pool({ connectionString: DATABASE_URL });
  migrate(pool).then(() => createServer(pool, SYNC_TOKEN).listen(PORT, () => console.log(`Listening on ${PORT}`)));
}
