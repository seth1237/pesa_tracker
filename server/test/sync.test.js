const { test } = require('node:test');
const assert = require('node:assert');
const { Pool } = require('pg');
const { createServer, migrate } = require('../server');

test('sync: auth, upsert, newest edit wins', async () => {
  const pool = new Pool({ connectionString: process.env.DATABASE_URL });
  await migrate(pool);
  await pool.query("DELETE FROM tx WHERE id = 'TEST000001'");
  const server = createServer(pool, 'secret').listen(0);
  const call = async (since, changes, token = 'secret') => {
    const res = await fetch(`http://localhost:${server.address().port}/sync`, {
      method: 'POST',
      headers: { authorization: `Bearer ${token}` },
      body: JSON.stringify({ since, changes }),
    });
    return { status: res.status, ...(await res.json()) };
  };
  const tx = { id: 'TEST000001', type: 'expense', amount: 100, fee: 0, balance: null, party: 'A', category: 'Other', time: 1, updated_at: 10 };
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
    await pool.query("DELETE FROM tx WHERE id = 'TEST000001'");
    server.close();
    await pool.end();
  }
});
