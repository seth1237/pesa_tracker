const { test } = require('node:test');
const assert = require('node:assert');
const { Pool } = require('pg');
const { createServer, migrate } = require('../server');

test('legacy sync: auth, upsert, newest edit wins', async () => {
  const pool = new Pool({ connectionString: process.env.DATABASE_URL });
  await migrate(pool);
  await pool.query("DELETE FROM tx WHERE id LIKE 'TEST%'");
  const server = createServer(pool, 'secret').listen(0);
  const call = async (since, changes, token = 'secret') => {
    const res = await fetch(`http://localhost:${server.address().port}/sync`, {
      method: 'POST',
      headers: { authorization: `Bearer ${token}` },
      body: JSON.stringify({ since, changes }),
    });
    return { status: res.status, ...(await res.json()) };
  };
  const tx = {
    id: 'TEST000001',
    type: 'expense',
    amount: 100,
    fee: 0,
    balance: null,
    party: 'A',
    category: 'Other',
    time: 1,
    updated_at: 10,
  };
  try {
    assert.equal((await call(0, [], 'wrong')).status, 401);
    const first = await call(0, [tx]);
    assert.deepEqual(first.changes.find((c) => c.id === tx.id), tx);
    await call(first.seq, [{ ...tx, category: 'Bills', updated_at: 20 }]);
    const stale = await call(first.seq, [{ ...tx, category: 'Health', updated_at: 15 }]);
    assert.equal(stale.changes[0].category, 'Bills');
    assert.equal((await call(stale.seq, [])).changes.length, 0);
    assert.equal((await call(0, [{ ...tx, id: 'TEST000002', type: 'nope' }])).status, 400);
  } finally {
    await pool.query("DELETE FROM tx WHERE id LIKE 'TEST%'");
    server.close();
    await pool.end();
  }
});

test('register, login, long-lived session sync', async () => {
  const pool = new Pool({ connectionString: process.env.DATABASE_URL });
  await migrate(pool);
  const email = `user_${Date.now()}@example.com`;
  await pool.query('DELETE FROM users WHERE email = $1', [email]);
  const server = createServer(pool, null).listen(0);
  const base = `http://localhost:${server.address().port}`;
  try {
    const health = await fetch(`${base}/health`);
    assert.equal(health.status, 200);

    const reg = await fetch(`${base}/auth/register`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ email, password: 'password123' }),
    });
    assert.equal(reg.status, 201);
    const session = await reg.json();
    assert.ok(session.token.length >= 32);
    assert.ok(session.expires_at);

    const bad = await fetch(`${base}/auth/login`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ email, password: 'nope' }),
    });
    assert.equal(bad.status, 401);

    const login = await fetch(`${base}/auth/login`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ email, password: 'password123' }),
    });
    assert.equal(login.status, 200);
    const { token } = await login.json();

    const tx = {
      id: `TESTU${Date.now()}`,
      type: 'expense',
      amount: 25000,
      fee: 0,
      balance: null,
      party: 'KPLC',
      category: 'Bills',
      time: Date.now(),
      updated_at: Date.now(),
    };
    const sync = await fetch(`${base}/sync`, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${token}`,
        'content-type': 'application/json',
      },
      body: JSON.stringify({ since: 0, changes: [tx] }),
    });
    assert.equal(sync.status, 200);
    const body = await sync.json();
    assert.ok(body.changes.some((c) => c.id === tx.id));
  } finally {
    await pool.query('DELETE FROM users WHERE email = $1', [email]);
    server.close();
    await pool.end();
  }
});
