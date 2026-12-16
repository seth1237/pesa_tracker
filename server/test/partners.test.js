const { test } = require('node:test');
const assert = require('node:assert');
const { Pool } = require('pg');
const { createServer, migrate } = require('../server');

test('partners: invite → accept → snapshot → cheer → nudge → pause', async () => {
  const pool = new Pool({ connectionString: process.env.DATABASE_URL });
  await migrate(pool);

  const stamp = Date.now();
  const emailA = `partner_a_${stamp}@example.com`;
  const emailB = `partner_b_${stamp}@example.com`;
  await pool.query('DELETE FROM users WHERE email = ANY($1)', [[emailA, emailB]]);

  const server = createServer(pool, null).listen(0);
  const base = `http://localhost:${server.address().port}`;

  const authJson = async (path, { method = 'GET', token, body } = {}) => {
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
    const regA = await authJson('/auth/register', {
      method: 'POST',
      body: { email: emailA, password: 'password123' },
    });
    assert.equal(regA.status, 201, JSON.stringify(regA));
    const tokenA = regA.token;

    const regB = await authJson('/auth/register', {
      method: 'POST',
      body: { email: emailB, password: 'password123' },
    });
    assert.equal(regB.status, 201, JSON.stringify(regB));
    const tokenB = regB.token;

    const invite = await authJson('/partners/invite', {
      method: 'POST',
      token: tokenA,
      body: { email: emailB, level: 1 },
    });
    assert.equal(invite.status, 201, JSON.stringify(invite));
    assert.ok(invite.partnership?.invite_code);
    assert.equal(invite.partnership.status, 'pending');
    assert.equal(invite.partnership.sharing_level, 1);
    const code = invite.partnership.invite_code;
    const partnershipId = invite.partnership.id;

    const accept = await authJson('/partners/accept', {
      method: 'POST',
      token: tokenB,
      body: { code, level: 1 },
    });
    assert.equal(accept.status, 200, JSON.stringify(accept));
    assert.equal(accept.partnership.status, 'active');

    const snap = await authJson(`/partners/${partnershipId}/snapshot`, {
      method: 'POST',
      token: tokenA,
      body: {
        goal_name: 'Emergency fund',
        goal_pct: 42,
        streak_weeks: 3,
        badges: ['first_goal'],
        weekly_band: 'near',
        purpose_totals: { Food: 15000 },
        secret_balance: 999999,
      },
    });
    assert.equal(snap.status, 200, JSON.stringify(snap));

    const listB = await authJson('/partners', { token: tokenB });
    assert.equal(listB.status, 200, JSON.stringify(listB));
    const peer = listB.partners.find((p) => p.id === partnershipId);
    assert.ok(peer);
    assert.equal(peer.snapshot.goal_name, 'Emergency fund');
    assert.equal(peer.snapshot.weekly_band, 'near');
    assert.equal(peer.snapshot.purpose_totals, undefined);
    assert.equal(peer.snapshot.secret_balance, undefined);

    const cheer = await authJson(`/partners/${partnershipId}/cheer`, {
      method: 'POST',
      token: tokenB,
      body: {},
    });
    assert.equal(cheer.status, 201, JSON.stringify(cheer));

    const nudge = await authJson(`/partners/${partnershipId}/nudge`, {
      method: 'POST',
      token: tokenB,
      body: {},
    });
    assert.equal(nudge.status, 201, JSON.stringify(nudge));

    const nudge2 = await authJson(`/partners/${partnershipId}/nudge`, {
      method: 'POST',
      token: tokenB,
      body: {},
    });
    assert.equal(nudge2.status, 429);

    const inbox = await authJson('/partners/inbox', { token: tokenA });
    assert.equal(inbox.status, 200, JSON.stringify(inbox));
    assert.ok(inbox.items?.length >= 2);

    const pause = await authJson(`/partners/${partnershipId}`, {
      method: 'PATCH',
      token: tokenA,
      body: { status: 'paused' },
    });
    assert.equal(pause.status, 200, JSON.stringify(pause));
    assert.equal(pause.partnership.status, 'paused');

    const sharing = await authJson('/partners/sharing', { token: tokenA });
    assert.equal(sharing.status, 200, JSON.stringify(sharing));
    assert.ok(Array.isArray(sharing.never_shared));
    assert.ok(sharing.never_shared.length >= 3);

    // Fresh pending invite can be revoked by inviter.
    const invite2 = await authJson('/partners/invite', {
      method: 'POST',
      token: tokenA,
      body: { email: `other_${stamp}@example.com`, level: 0 },
    });
    assert.equal(invite2.status, 201, JSON.stringify(invite2));
    const pendingId = invite2.partnership.id;
    const revoke = await authJson('/partners/decline', {
      method: 'POST',
      token: tokenA,
      body: { partnership_id: pendingId },
    });
    assert.equal(revoke.status, 200, JSON.stringify(revoke));
    const after = await authJson('/partners', { token: tokenA });
    assert.equal(
      after.partners.some((p) => p.id === pendingId),
      false,
    );
  } finally {
    await pool.query(
      `DELETE FROM partnership WHERE inviter_id IN (SELECT id FROM users WHERE email = ANY($1))
         OR invitee_id IN (SELECT id FROM users WHERE email = ANY($1))`,
      [[emailA, emailB]],
    );
    await pool.query('DELETE FROM users WHERE email = ANY($1)', [[emailA, emailB]]);
    server.close();
    await pool.end();
  }
});
