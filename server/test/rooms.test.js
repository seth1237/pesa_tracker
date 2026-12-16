const { test } = require('node:test');
const assert = require('node:assert');
const { Pool } = require('pg');
const { createServer, migrate } = require('../server');

test('rooms: create → join → contribute → confirm → chat → leaderboard', async () => {
  const pool = new Pool({ connectionString: process.env.DATABASE_URL });
  await migrate(pool);
  const stamp = Date.now();
  const emailA = `room_a_${stamp}@example.com`;
  const emailB = `room_b_${stamp}@example.com`;
  await pool.query('DELETE FROM users WHERE email = ANY($1)', [[emailA, emailB]]);

  const server = createServer(pool, null).listen(0);
  const base = `http://localhost:${server.address().port}`;

  const call = async (path, { method = 'GET', token, body } = {}) => {
    const headers = {};
    if (token) headers.authorization = `Bearer ${token}`;
    if (body != null) headers['content-type'] = 'application/json';
    const res = await fetch(`${base}${path}`, {
      method,
      headers,
      body: body == null ? undefined : JSON.stringify(body),
    });
    const text = await res.text();
    let json = {};
    try {
      json = text ? JSON.parse(text) : {};
    } catch {
      json = { raw: text };
    }
    return { status: res.status, ...json };
  };

  try {
    const a = await call('/auth/register', {
      method: 'POST',
      body: { email: emailA, password: 'password123' },
    });
    const b = await call('/auth/register', {
      method: 'POST',
      body: { email: emailB, password: 'password123' },
    });
    assert.equal(a.status, 201);
    assert.equal(b.status, 201);

    const created = await call('/rooms', {
      method: 'POST',
      token: a.token,
      body: {
        name: 'Chama test',
        visibility: 'public',
        target_cents: 10000000,
        agreed_cents: 50000,
        frequency: 'week',
        destination_text: 'Till 123456',
      },
    });
    assert.equal(created.status, 201, JSON.stringify(created));
    const roomId = created.room.id;
    const code = created.room.invite_code;

    const joined = await call('/rooms/join', {
      method: 'POST',
      token: b.token,
      body: { code },
    });
    assert.equal(joined.status, 200, JSON.stringify(joined));

    const contrib = await call(`/rooms/${roomId}/contributions`, {
      method: 'POST',
      token: b.token,
      body: { amount_cents: 50000 },
    });
    assert.equal(contrib.status, 201, JSON.stringify(contrib));

    const confirm = await call(
      `/rooms/${roomId}/contributions/${contrib.contribution.id}/confirm`,
      { method: 'POST', token: a.token, body: {} },
    );
    assert.equal(confirm.status, 200, JSON.stringify(confirm));
    assert.equal(confirm.contribution.status, 'confirmed');

    const msg = await call(`/rooms/${roomId}/messages`, {
      method: 'POST',
      token: a.token,
      body: { body: 'Welcome to the room!' },
    });
    assert.equal(msg.status, 201, JSON.stringify(msg));

    const inbox = await call(`/rooms/${roomId}/messages`, { token: b.token });
    assert.equal(inbox.status, 200);
    assert.ok(inbox.messages.length >= 1);

    const board = await call(`/rooms/${roomId}/leaderboard?board=consistency`, {
      token: a.token,
    });
    assert.equal(board.status, 200, JSON.stringify(board));
    assert.ok(board.entries.length >= 1);
    assert.ok(board.entries[0].title);

    const pub = await call('/rooms/public', { token: b.token });
    assert.equal(pub.status, 200);
    assert.ok(pub.rooms.some((r) => r.id === roomId));
  } finally {
    await pool.query(
      `DELETE FROM room WHERE owner_id IN (SELECT id FROM users WHERE email = ANY($1))`,
      [[emailA, emailB]],
    );
    await pool.query('DELETE FROM users WHERE email = ANY($1)', [[emailA, emailB]]);
    server.close();
    await pool.end();
  }
});
