const crypto = require('node:crypto');
const { sendPartnerInviteEmail } = require('./mail');

const CONSENT_VERSION = 'partners-v1-2026-12';
const INVITE_TTL_MS = 7 * 24 * 60 * 60 * 1000;
const PUBLIC_BASE = process.env.PUBLIC_BASE || 'https://pesa.codewithseth.co.ke';
const NUDGE_BODY = 'gentle_nudge_v1';
const CHEER_BODY = 'cheer_v1';

const NEVER_SHARED = [
  'Exact amounts',
  'Payees and account names',
  'Balances',
  'Individual payments',
  'SMS text',
];

function inviteCode() {
  return crypto.randomBytes(5).toString('hex'); // 10 hex chars
}

function inviteLink(code) {
  return `${PUBLIC_BASE}/join/p/${code}`;
}

function displayName(email) {
  if (!email) return 'Partner';
  const local = String(email).split('@')[0] || 'Partner';
  return local.length <= 18 ? local : `${local.slice(0, 16)}…`;
}

function clampLevel(n) {
  const v = Number(n);
  if (!Number.isFinite(v)) return 0;
  return Math.max(0, Math.min(2, Math.trunc(v)));
}

/** Strip snapshot fields above the consented level. */
function filterSnapshot(payload, level) {
  const src = payload && typeof payload === 'object' ? payload : {};
  const out = {
    goal_name: src.goal_name == null ? null : String(src.goal_name).slice(0, 80),
    goal_pct: Number.isFinite(Number(src.goal_pct))
      ? Math.max(0, Math.min(150, Number(src.goal_pct)))
      : null,
    streak_weeks: Number.isFinite(Number(src.streak_weeks))
      ? Math.max(0, Math.trunc(Number(src.streak_weeks)))
      : 0,
    badges: Array.isArray(src.badges)
      ? src.badges.map(String).slice(0, 20)
      : [],
  };
  if (level >= 1) {
    const band = String(src.weekly_band || '');
    out.weekly_band = ['below', 'near', 'above'].includes(band) ? band : null;
  }
  if (level >= 2 && src.purpose_totals && typeof src.purpose_totals === 'object') {
    const totals = {};
    for (const [k, v] of Object.entries(src.purpose_totals)) {
      const cents = Number(v);
      if (!Number.isFinite(cents)) continue;
      // Round to nearest 100 Ksh (= 10000 cents).
      totals[String(k).slice(0, 40)] = Math.round(cents / 10000) * 10000;
    }
    out.purpose_totals = totals;
  }
  return out;
}

async function loadPartnership(pool, id) {
  const { rows } = await pool.query(`SELECT * FROM partnership WHERE id = $1`, [id]);
  return rows[0] || null;
}

async function userInPartnership(row, userId) {
  return row && (row.inviter_id === userId || row.invitee_id === userId);
}

async function peerEmail(pool, row, userId) {
  const peerId = row.inviter_id === userId ? row.invitee_id : row.inviter_id;
  if (!peerId) {
    return row.invite_email || null;
  }
  const { rows } = await pool.query(`SELECT email FROM users WHERE id = $1`, [peerId]);
  return rows[0]?.email || null;
}

function serializePartnership(row, { peerEmail: email, snapshot, meIsInviter }) {
  return {
    id: row.id,
    status: row.status,
    sharing_level: row.sharing_level,
    invite_code: row.invite_code,
    invite_link: inviteLink(row.invite_code),
    invite_email: row.invite_email,
    expires_at: row.expires_at,
    accepted_at: row.accepted_at,
    created_at: row.created_at,
    peer_name: displayName(email),
    peer_email: email,
    role: meIsInviter ? 'inviter' : 'invitee',
    snapshot: snapshot || null,
  };
}

/**
 * Handle /partners/* routes. Returns true if handled.
 */
async function handlePartners(req, res, { pool, auth, url, send, readJson }) {
  if (!url.startsWith('/partners')) return false;

  const needUser = () => {
    if (!auth || auth.kind !== 'user') {
      send(401, { error: 'Sign in to use Partners.' });
      return null;
    }
    return auth;
  };

  // GET /partners
  if (req.method === 'GET' && url === '/partners') {
    const a = needUser();
    if (!a) return true;
    const { rows } = await pool.query(
      `SELECT * FROM partnership
       WHERE (inviter_id = $1 OR invitee_id = $1)
         AND status IN ('pending','active','paused')
       ORDER BY created_at DESC`,
      [a.userId],
    );
    const list = [];
    for (const row of rows) {
      if (row.status === 'pending' && new Date(row.expires_at) < new Date()) {
        await pool.query(
          `UPDATE partnership SET status = 'ended' WHERE id = $1 AND status = 'pending'`,
          [row.id],
        );
        continue;
      }
      const email = await peerEmail(pool, row, a.userId);
      let snapshot = null;
      if (row.status === 'active' || row.status === 'paused') {
        const peerId = row.inviter_id === a.userId ? row.invitee_id : row.inviter_id;
        if (peerId) {
          const { rows: snaps } = await pool.query(
            `SELECT payload_json FROM partner_snapshot
             WHERE partnership_id = $1 AND user_id = $2`,
            [row.id, peerId],
          );
          if (snaps[0]) snapshot = snaps[0].payload_json;
        }
      }
      list.push(
        serializePartnership(row, {
          peerEmail: email,
          snapshot,
          meIsInviter: row.inviter_id === a.userId,
        }),
      );
    }
    return send(200, { partners: list, consent_version: CONSENT_VERSION });
  }

  // GET /partners/sharing
  if (req.method === 'GET' && url === '/partners/sharing') {
    const a = needUser();
    if (!a) return true;
    const { rows } = await pool.query(
      `SELECT * FROM partnership
       WHERE (inviter_id = $1 OR invitee_id = $1)
         AND status IN ('active','paused','pending')
       ORDER BY created_at DESC`,
      [a.userId],
    );
    const partners = [];
    for (const row of rows) {
      const email = await peerEmail(pool, row, a.userId);
      partners.push({
        id: row.id,
        peer_name: displayName(email),
        sharing_level: row.sharing_level,
        status: row.status,
      });
    }
    return send(200, {
      partners,
      never_shared: NEVER_SHARED,
      consent_version: CONSENT_VERSION,
    });
  }

  // GET /partners/inbox?since=ISO
  if (req.method === 'GET' && url === '/partners/inbox') {
    const a = needUser();
    if (!a) return true;
    const q = (req.url || '').split('?')[1] || '';
    const params = new URLSearchParams(q);
    const since = params.get('since');
    const sinceDate = since ? new Date(since) : new Date(0);
    const { rows } = await pool.query(
      `SELECT r.*, p.inviter_id, p.invitee_id
       FROM partner_reaction r
       JOIN partnership p ON p.id = r.partnership_id
       WHERE (p.inviter_id = $1 OR p.invitee_id = $1)
         AND r.from_user_id <> $1
         AND r.created_at > $2
       ORDER BY r.created_at ASC
       LIMIT 100`,
      [a.userId, sinceDate.toISOString()],
    );
    return send(200, {
      items: rows.map((r) => ({
        id: r.id,
        partnership_id: r.partnership_id,
        kind: r.kind,
        body_key: r.body_key,
        created_at: r.created_at,
      })),
    });
  }

  // POST /partners/invite
  if (req.method === 'POST' && url === '/partners/invite') {
    const a = needUser();
    if (!a) return true;
    const body = await readJson(req);
    const level = clampLevel(body.level ?? 0);
    let inviteEmail = String(body.email || '').trim().toLowerCase();
    if (inviteEmail && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(inviteEmail)) {
      return send(400, { error: 'Enter a valid email.' });
    }
    if (inviteEmail === a.email) {
      return send(400, { error: 'You cannot invite yourself.' });
    }
    let inviteeId = null;
    if (inviteEmail) {
      const { rows } = await pool.query(`SELECT id FROM users WHERE email = $1`, [inviteEmail]);
      inviteeId = rows[0]?.id || null;
    } else {
      inviteEmail = null;
    }
    const code = inviteCode();
    const expires = new Date(Date.now() + INVITE_TTL_MS);
    const { rows } = await pool.query(
      `INSERT INTO partnership
         (inviter_id, invitee_id, invite_email, invite_code, sharing_level, status, expires_at)
       VALUES ($1, $2, $3, $4, $5, 'pending', $6)
       RETURNING *`,
      [a.userId, inviteeId, inviteEmail, code, level, expires.toISOString()],
    );
    const row = rows[0];
    await pool.query(
      `INSERT INTO partner_consent (partnership_id, user_id, level, consent_version)
       VALUES ($1, $2, $3, $4)
       ON CONFLICT (partnership_id, user_id) DO UPDATE
         SET level = excluded.level, consent_version = excluded.consent_version,
             accepted_at = now(), revoked_at = NULL`,
      [row.id, a.userId, level, CONSENT_VERSION],
    );

    let emailSent = false;
    let emailError = null;
    if (inviteEmail) {
      const mail = await sendPartnerInviteEmail({
        to: inviteEmail,
        inviterEmail: a.email,
        inviteCode: code,
        inviteLink: inviteLink(code),
        sharingLevel: level,
      });
      emailSent = Boolean(mail.sent);
      emailError = mail.error || null;
    }

    return send(201, {
      partnership: serializePartnership(row, {
        peerEmail: inviteEmail,
        snapshot: null,
        meIsInviter: true,
      }),
      consent_version: CONSENT_VERSION,
      email_sent: emailSent,
      email_error: emailError,
    });
  }

  // POST /partners/accept
  if (req.method === 'POST' && url === '/partners/accept') {
    const a = needUser();
    if (!a) return true;
    const body = await readJson(req);
    const code = String(body.code || '').trim().toLowerCase();
    if (!code) return send(400, { error: 'Invite code required.' });
    const { rows } = await pool.query(
      `SELECT * FROM partnership WHERE lower(invite_code) = $1`,
      [code],
    );
    const row = rows[0];
    if (!row) return send(404, { error: 'Invite not found.' });
    if (row.status !== 'pending') return send(409, { error: 'Invite is no longer open.' });
    if (new Date(row.expires_at) < new Date()) {
      await pool.query(`UPDATE partnership SET status = 'ended' WHERE id = $1`, [row.id]);
      return send(410, { error: 'Invite expired.' });
    }
    if (row.inviter_id === a.userId) {
      return send(400, { error: 'You sent this invite.' });
    }
    if (row.invitee_id && row.invitee_id !== a.userId) {
      return send(403, { error: 'This invite is for another account.' });
    }
    if (row.invite_email && row.invite_email !== a.email && !row.invitee_id) {
      // Email was specified but different account — allow if code is known (link share).
    }
    const level = clampLevel(body.level ?? row.sharing_level);
    const { rows: updated } = await pool.query(
      `UPDATE partnership
       SET invitee_id = $2, sharing_level = $3, status = 'active', accepted_at = now()
       WHERE id = $1 AND status = 'pending'
       RETURNING *`,
      [row.id, a.userId, level],
    );
    await pool.query(
      `INSERT INTO partner_consent (partnership_id, user_id, level, consent_version)
       VALUES ($1, $2, $3, $4)
       ON CONFLICT (partnership_id, user_id) DO UPDATE
         SET level = excluded.level, consent_version = excluded.consent_version,
             accepted_at = now(), revoked_at = NULL`,
      [row.id, a.userId, level, CONSENT_VERSION],
    );
    // Align inviter consent to accepted level too.
    await pool.query(
      `UPDATE partner_consent SET level = $2 WHERE partnership_id = $1 AND user_id = $3`,
      [row.id, level, row.inviter_id],
    );
    const email = await peerEmail(pool, updated[0], a.userId);
    return send(200, {
      partnership: serializePartnership(updated[0], {
        peerEmail: email,
        snapshot: null,
        meIsInviter: false,
      }),
    });
  }

  // POST /partners/decline
  if (req.method === 'POST' && url === '/partners/decline') {
    const a = needUser();
    if (!a) return true;
    const body = await readJson(req);
    let row = null;
    if (body.partnership_id) {
      row = await loadPartnership(pool, body.partnership_id);
    } else if (body.code) {
      const { rows } = await pool.query(
        `SELECT * FROM partnership WHERE lower(invite_code) = $1`,
        [String(body.code).trim().toLowerCase()],
      );
      row = rows[0] || null;
    }
    if (!row) return send(404, { error: 'Invite not found.' });
    if (row.status !== 'pending') return send(409, { error: 'Invite is not pending.' });
    if (row.inviter_id === a.userId) {
      await pool.query(`UPDATE partnership SET status = 'ended' WHERE id = $1`, [row.id]);
      return send(200, { ok: true });
    }
    await pool.query(
      `UPDATE partnership SET status = 'declined', invitee_id = COALESCE(invitee_id, $2) WHERE id = $1`,
      [row.id, a.userId],
    );
    return send(200, { ok: true });
  }

  // PATCH /partners/:id
  const patchMatch = /^\/partners\/([0-9a-f-]{36})$/i.exec(url);
  if (req.method === 'PATCH' && patchMatch) {
    const a = needUser();
    if (!a) return true;
    const row = await loadPartnership(pool, patchMatch[1]);
    if (!row || !(await userInPartnership(row, a.userId))) {
      return send(404, { error: 'Partnership not found.' });
    }
    const body = await readJson(req);
    const sets = [];
    const args = [row.id];
    if (body.sharing_level != null) {
      args.push(clampLevel(body.sharing_level));
      sets.push(`sharing_level = $${args.length}`);
      await pool.query(
        `UPDATE partner_consent SET level = $2 WHERE partnership_id = $1 AND revoked_at IS NULL`,
        [row.id, clampLevel(body.sharing_level)],
      );
    }
    if (body.status) {
      const st = String(body.status);
      if (!['paused', 'active', 'ended'].includes(st)) {
        return send(400, { error: 'Invalid status.' });
      }
      if (st === 'active' && row.status === 'paused') {
        args.push('active');
        sets.push(`status = $${args.length}`);
      } else if (st === 'paused' && row.status === 'active') {
        args.push('paused');
        sets.push(`status = $${args.length}`);
      } else if (st === 'ended' && ['pending', 'active', 'paused'].includes(row.status)) {
        // Inviter/invitee may revoke a pending invite or end an active partnership.
        args.push('ended');
        sets.push(`status = $${args.length}`);
        await pool.query(
          `UPDATE partner_consent SET revoked_at = now()
           WHERE partnership_id = $1 AND revoked_at IS NULL`,
          [row.id],
        );
      } else if (st !== row.status) {
        return send(409, { error: `Cannot change status from ${row.status} to ${st}.` });
      }
    }
    if (!sets.length) return send(400, { error: 'Nothing to update.' });
    const { rows } = await pool.query(
      `UPDATE partnership SET ${sets.join(', ')} WHERE id = $1 RETURNING *`,
      args,
    );
    const email = await peerEmail(pool, rows[0], a.userId);
    return send(200, {
      partnership: serializePartnership(rows[0], {
        peerEmail: email,
        snapshot: null,
        meIsInviter: rows[0].inviter_id === a.userId,
      }),
    });
  }

  // POST /partners/:id/snapshot
  const snapMatch = /^\/partners\/([0-9a-f-]{36})\/snapshot$/i.exec(url);
  if (req.method === 'POST' && snapMatch) {
    const a = needUser();
    if (!a) return true;
    const row = await loadPartnership(pool, snapMatch[1]);
    if (!row || !(await userInPartnership(row, a.userId))) {
      return send(404, { error: 'Partnership not found.' });
    }
    if (row.status !== 'active' && row.status !== 'paused') {
      return send(409, { error: 'Partnership is not active.' });
    }
    const body = await readJson(req);
    const filtered = filterSnapshot(body.snapshot || body, row.sharing_level);
    await pool.query(
      `INSERT INTO partner_snapshot (partnership_id, user_id, payload_json, updated_at)
       VALUES ($1, $2, $3::jsonb, now())
       ON CONFLICT (partnership_id, user_id) DO UPDATE
         SET payload_json = excluded.payload_json, updated_at = now()`,
      [row.id, a.userId, JSON.stringify(filtered)],
    );
    return send(200, { ok: true, snapshot: filtered });
  }

  // POST /partners/:id/cheer
  const cheerMatch = /^\/partners\/([0-9a-f-]{36})\/cheer$/i.exec(url);
  if (req.method === 'POST' && cheerMatch) {
    const a = needUser();
    if (!a) return true;
    const row = await loadPartnership(pool, cheerMatch[1]);
    if (!row || !(await userInPartnership(row, a.userId))) {
      return send(404, { error: 'Partnership not found.' });
    }
    if (row.status !== 'active') return send(409, { error: 'Partnership is not active.' });
    const { rows } = await pool.query(
      `INSERT INTO partner_reaction (partnership_id, from_user_id, kind, body_key)
       VALUES ($1, $2, 'cheer', $3) RETURNING id, created_at`,
      [row.id, a.userId, CHEER_BODY],
    );
    return send(201, { id: rows[0].id, kind: 'cheer', created_at: rows[0].created_at });
  }

  // POST /partners/:id/nudge
  const nudgeMatch = /^\/partners\/([0-9a-f-]{36})\/nudge$/i.exec(url);
  if (req.method === 'POST' && nudgeMatch) {
    const a = needUser();
    if (!a) return true;
    const row = await loadPartnership(pool, nudgeMatch[1]);
    if (!row || !(await userInPartnership(row, a.userId))) {
      return send(404, { error: 'Partnership not found.' });
    }
    if (row.status !== 'active') return send(409, { error: 'Partnership is not active.' });
    const { rows: recent } = await pool.query(
      `SELECT id FROM partner_reaction
       WHERE partnership_id = $1 AND from_user_id = $2 AND kind = 'nudge'
         AND created_at > now() - interval '1 day'
       LIMIT 1`,
      [row.id, a.userId],
    );
    if (recent.length) {
      return send(429, { error: 'You already sent a gentle nudge today.' });
    }
    const { rows } = await pool.query(
      `INSERT INTO partner_reaction (partnership_id, from_user_id, kind, body_key)
       VALUES ($1, $2, 'nudge', $3) RETURNING id, created_at`,
      [row.id, a.userId, NUDGE_BODY],
    );
    return send(201, { id: rows[0].id, kind: 'nudge', created_at: rows[0].created_at });
  }

  send(404, { error: 'not found' });
  return true;
}

module.exports = {
  handlePartners,
  CONSENT_VERSION,
  NEVER_SHARED,
  filterSnapshot,
  inviteLink,
};
