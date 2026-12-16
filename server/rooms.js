const crypto = require('node:crypto');
const { sendPartnerInviteEmail } = require('./mail');

const PUBLIC_BASE = process.env.PUBLIC_BASE || 'https://pesa.codewithseth.co.ke';
const MSG_RATE_MS = 1500;
const MSG_MAX_LEN = 500;

function inviteCode() {
  return crypto.randomBytes(5).toString('hex');
}

function roomInviteLink(code) {
  return `${PUBLIC_BASE}/join/r/${code}`;
}

function displayName(email) {
  if (!email) return 'Member';
  const local = String(email).split('@')[0] || 'Member';
  return local.length <= 18 ? local : `${local.slice(0, 16)}…`;
}

function startOfPeriod(freq, now = new Date()) {
  const d = new Date(now);
  if (freq === 'month') {
    return new Date(d.getFullYear(), d.getMonth(), 1);
  }
  // week starting Monday
  const day = new Date(d.getFullYear(), d.getMonth(), d.getDate());
  const offset = (day.getDay() + 6) % 7;
  day.setDate(day.getDate() - offset);
  day.setHours(0, 0, 0, 0);
  return day;
}

async function loadRoom(pool, id) {
  const { rows } = await pool.query(`SELECT * FROM room WHERE id = $1`, [id]);
  return rows[0] || null;
}

async function loadMembership(pool, roomId, userId) {
  const { rows } = await pool.query(
    `SELECT * FROM room_member WHERE room_id = $1 AND user_id = $2`,
    [roomId, userId],
  );
  return rows[0] || null;
}

async function memberCount(pool, roomId) {
  const { rows } = await pool.query(
    `SELECT COUNT(*)::int AS n FROM room_member WHERE room_id = $1`,
    [roomId],
  );
  return rows[0]?.n || 0;
}

async function roomTotals(pool, roomId) {
  const { rows } = await pool.query(
    `SELECT COALESCE(SUM(amount_cents), 0)::bigint AS total
     FROM room_contribution WHERE room_id = $1`,
    [roomId],
  );
  return Number(rows[0]?.total || 0);
}

async function serializeRoom(pool, row, userId) {
  const mem = userId ? await loadMembership(pool, row.id, userId) : null;
  const members = await memberCount(pool, row.id);
  const total = await roomTotals(pool, row.id);
  return {
    id: row.id,
    name: row.name,
    visibility: row.visibility,
    target_cents: Number(row.target_cents),
    due_at: row.due_at,
    destination_text: row.destination_text || '',
    agreed_cents: row.agreed_cents == null ? null : Number(row.agreed_cents),
    frequency: row.frequency,
    invite_code: row.invite_code,
    invite_link: roomInviteLink(row.invite_code),
    owner_id: row.owner_id,
    status: row.status,
    created_at: row.created_at,
    member_count: members,
    total_cents: total,
    my_role: mem?.role || null,
    show_amounts: mem ? Boolean(mem.show_amounts) : true,
    appear_in_rankings: mem ? Boolean(mem.appear_in_rankings) : true,
    is_member: Boolean(mem),
  };
}

/**
 * Handle /rooms/* routes. Returns false when path is not under /rooms.
 */
async function handleRooms(req, res, { pool, auth, url, send, readJson }) {
  if (!url.startsWith('/rooms')) return false;

  const needUser = () => {
    if (!auth || auth.kind !== 'user') {
      send(401, { error: 'Sign in to use Rooms.' });
      return null;
    }
    return auth;
  };

  // GET /rooms — my rooms
  if (req.method === 'GET' && url === '/rooms') {
    const a = needUser();
    if (!a) return true;
    const { rows } = await pool.query(
      `SELECT r.* FROM room r
       JOIN room_member m ON m.room_id = r.id
       WHERE m.user_id = $1 AND r.status = 'open'
       ORDER BY r.created_at DESC`,
      [a.userId],
    );
    const rooms = [];
    for (const row of rows) rooms.push(await serializeRoom(pool, row, a.userId));
    return send(200, { rooms });
  }

  // GET /rooms/public — browse
  if (req.method === 'GET' && url === '/rooms/public') {
    const a = needUser();
    if (!a) return true;
    const { rows } = await pool.query(
      `SELECT * FROM room
       WHERE visibility = 'public' AND status = 'open'
       ORDER BY created_at DESC
       LIMIT 50`,
    );
    const rooms = [];
    for (const row of rows) rooms.push(await serializeRoom(pool, row, a.userId));
    return send(200, { rooms });
  }

  // POST /rooms — create
  if (req.method === 'POST' && url === '/rooms') {
    const a = needUser();
    if (!a) return true;
    const body = await readJson(req);
    const name = String(body.name || '').trim().slice(0, 80);
    if (!name) return send(400, { error: 'Room name required.' });
    const target = Math.trunc(Number(body.target_cents));
    if (!Number.isFinite(target) || target <= 0) {
      return send(400, { error: 'Enter a positive target.' });
    }
    const visibility = body.visibility === 'public' ? 'public' : 'private';
    const destination = String(body.destination_text || '').trim().slice(0, 200);
    const frequency = body.frequency === 'month' ? 'month' : 'week';
    let agreed = null;
    if (body.agreed_cents != null && body.agreed_cents !== '') {
      agreed = Math.trunc(Number(body.agreed_cents));
      if (!Number.isFinite(agreed) || agreed < 0) {
        return send(400, { error: 'Invalid agreed amount.' });
      }
    }
    let dueAt = null;
    if (body.due_at) {
      const d = new Date(body.due_at);
      if (!Number.isNaN(d.getTime())) dueAt = d.toISOString();
    }
    const code = inviteCode();
    const { rows } = await pool.query(
      `INSERT INTO room
         (name, visibility, target_cents, due_at, destination_text,
          agreed_cents, frequency, invite_code, owner_id)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)
       RETURNING *`,
      [name, visibility, target, dueAt, destination, agreed, frequency, code, a.userId],
    );
    const row = rows[0];
    await pool.query(
      `INSERT INTO room_member (room_id, user_id, role)
       VALUES ($1, $2, 'owner')`,
      [row.id, a.userId],
    );

    let emailSent = false;
    if (body.invite_email) {
      const to = String(body.invite_email).trim().toLowerCase();
      if (/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(to)) {
        const mail = await sendPartnerInviteEmail({
          to,
          inviterEmail: a.email,
          inviteCode: code,
          inviteLink: roomInviteLink(code),
          sharingLevel: 0,
          kind: 'room',
        });
        emailSent = Boolean(mail.sent);
      }
    }

    return send(201, {
      room: await serializeRoom(pool, row, a.userId),
      email_sent: emailSent,
    });
  }

  // POST /rooms/join
  if (req.method === 'POST' && url === '/rooms/join') {
    const a = needUser();
    if (!a) return true;
    const body = await readJson(req);
    let row = null;
    if (body.room_id) {
      row = await loadRoom(pool, body.room_id);
    } else if (body.code) {
      const code = String(body.code).trim().toLowerCase();
      const { rows } = await pool.query(
        `SELECT * FROM room WHERE lower(invite_code) = $1`,
        [code],
      );
      row = rows[0] || null;
    }
    if (!row || row.status !== 'open') {
      return send(404, { error: 'Room not found.' });
    }
    if (row.visibility === 'private' && body.room_id && !body.code) {
      // joining private by id alone is ok only if already invited via code path preferred
    }
    const existing = await loadMembership(pool, row.id, a.userId);
    if (existing) {
      return send(200, { room: await serializeRoom(pool, row, a.userId) });
    }
    if (row.visibility === 'private' && !body.code) {
      return send(403, { error: 'Private rooms need an invite code.' });
    }
    await pool.query(
      `INSERT INTO room_member (room_id, user_id, role)
       VALUES ($1, $2, 'member')
       ON CONFLICT DO NOTHING`,
      [row.id, a.userId],
    );
    return send(200, { room: await serializeRoom(pool, row, a.userId) });
  }

  // GET /rooms/:id
  const getMatch = /^\/rooms\/([0-9a-f-]{36})$/i.exec(url);
  if (req.method === 'GET' && getMatch) {
    const a = needUser();
    if (!a) return true;
    const row = await loadRoom(pool, getMatch[1]);
    if (!row) return send(404, { error: 'Room not found.' });
    const mem = await loadMembership(pool, row.id, a.userId);
    if (!mem && row.visibility !== 'public') {
      return send(403, { error: 'Not a member of this room.' });
    }
    const out = await serializeRoom(pool, row, a.userId);
    const { rows: members } = await pool.query(
      `SELECT m.*, u.email FROM room_member m
       JOIN users u ON u.id = m.user_id
       WHERE m.room_id = $1
       ORDER BY m.joined_at ASC`,
      [row.id],
    );
    out.members = members.map((m) => ({
      user_id: m.user_id,
      role: m.role,
      display_name: displayName(m.email),
      appear_in_rankings: Boolean(m.appear_in_rankings),
      show_amounts: Boolean(m.show_amounts),
    }));
    return send(200, { room: out });
  }

  // PATCH /rooms/:id — settings / close
  const patchMatch = /^\/rooms\/([0-9a-f-]{36})$/i.exec(url);
  if (req.method === 'PATCH' && patchMatch) {
    const a = needUser();
    if (!a) return true;
    const row = await loadRoom(pool, patchMatch[1]);
    if (!row) return send(404, { error: 'Room not found.' });
    const mem = await loadMembership(pool, row.id, a.userId);
    if (!mem) return send(403, { error: 'Not a member.' });
    const body = await readJson(req);

    if (body.show_amounts != null || body.appear_in_rankings != null) {
      await pool.query(
        `UPDATE room_member SET
           show_amounts = COALESCE($3, show_amounts),
           appear_in_rankings = COALESCE($4, appear_in_rankings)
         WHERE room_id = $1 AND user_id = $2`,
        [
          row.id,
          a.userId,
          body.show_amounts == null ? null : Boolean(body.show_amounts),
          body.appear_in_rankings == null ? null : Boolean(body.appear_in_rankings),
        ],
      );
    }

    if (body.status === 'closed' && (mem.role === 'owner' || row.owner_id === a.userId)) {
      await pool.query(`UPDATE room SET status = 'closed' WHERE id = $1`, [row.id]);
    }

    if (
      (body.name || body.target_cents != null || body.destination_text != null ||
        body.visibility || body.agreed_cents != null || body.frequency) &&
      (mem.role === 'owner' || mem.role === 'admin')
    ) {
      const sets = [];
      const args = [row.id];
      if (body.name) {
        args.push(String(body.name).trim().slice(0, 80));
        sets.push(`name = $${args.length}`);
      }
      if (body.target_cents != null) {
        args.push(Math.trunc(Number(body.target_cents)));
        sets.push(`target_cents = $${args.length}`);
      }
      if (body.destination_text != null) {
        args.push(String(body.destination_text).trim().slice(0, 200));
        sets.push(`destination_text = $${args.length}`);
      }
      if (body.visibility === 'public' || body.visibility === 'private') {
        args.push(body.visibility);
        sets.push(`visibility = $${args.length}`);
      }
      if (body.frequency === 'week' || body.frequency === 'month') {
        args.push(body.frequency);
        sets.push(`frequency = $${args.length}`);
      }
      if (body.agreed_cents != null) {
        args.push(Math.trunc(Number(body.agreed_cents)));
        sets.push(`agreed_cents = $${args.length}`);
      }
      if (sets.length) {
        await pool.query(
          `UPDATE room SET ${sets.join(', ')} WHERE id = $1`,
          args,
        );
      }
    }

    const updated = await loadRoom(pool, row.id);
    return send(200, { room: await serializeRoom(pool, updated, a.userId) });
  }

  // POST /rooms/:id/leave
  const leaveMatch = /^\/rooms\/([0-9a-f-]{36})\/leave$/i.exec(url);
  if (req.method === 'POST' && leaveMatch) {
    const a = needUser();
    if (!a) return true;
    const row = await loadRoom(pool, leaveMatch[1]);
    if (!row) return send(404, { error: 'Room not found.' });
    if (row.owner_id === a.userId) {
      return send(400, { error: 'Owner cannot leave. Close the room instead.' });
    }
    await pool.query(
      `DELETE FROM room_member WHERE room_id = $1 AND user_id = $2`,
      [row.id, a.userId],
    );
    return send(200, { ok: true });
  }

  // GET /rooms/:id/contributions
  const contribList = /^\/rooms\/([0-9a-f-]{36})\/contributions$/i.exec(url);
  if (req.method === 'GET' && contribList) {
    const a = needUser();
    if (!a) return true;
    const mem = await loadMembership(pool, contribList[1], a.userId);
    if (!mem) return send(403, { error: 'Not a member.' });
    const { rows } = await pool.query(
      `SELECT c.*, u.email FROM room_contribution c
       JOIN users u ON u.id = c.user_id
       WHERE c.room_id = $1
       ORDER BY c.created_at DESC
       LIMIT 100`,
      [contribList[1]],
    );
    const viewer = await loadMembership(pool, contribList[1], a.userId);
    return send(200, {
      contributions: rows.map((c) => ({
        id: c.id,
        user_id: c.user_id,
        display_name: displayName(c.email),
        amount_cents: viewer.show_amounts || c.user_id === a.userId
          ? Number(c.amount_cents)
          : null,
        time_ms: Number(c.time_ms),
        status: c.status,
        created_at: c.created_at,
      })),
    });
  }

  // POST /rooms/:id/contributions — self-report
  if (req.method === 'POST' && contribList) {
    const a = needUser();
    if (!a) return true;
    const mem = await loadMembership(pool, contribList[1], a.userId);
    if (!mem) return send(403, { error: 'Not a member.' });
    const body = await readJson(req);
    const amount = Math.trunc(Number(body.amount_cents));
    if (!Number.isFinite(amount) || amount <= 0) {
      return send(400, { error: 'Enter a positive amount.' });
    }
    const timeMs = Number.isFinite(Number(body.time_ms))
      ? Math.trunc(Number(body.time_ms))
      : Date.now();
    const { rows } = await pool.query(
      `INSERT INTO room_contribution (room_id, user_id, amount_cents, time_ms, status)
       VALUES ($1, $2, $3, $4, 'self_reported')
       RETURNING *`,
      [contribList[1], a.userId, amount, timeMs],
    );
    return send(201, {
      contribution: {
        id: rows[0].id,
        user_id: a.userId,
        amount_cents: amount,
        time_ms: timeMs,
        status: 'self_reported',
        created_at: rows[0].created_at,
      },
    });
  }

  // POST /rooms/:id/contributions/:cid/confirm
  const confirmMatch =
    /^\/rooms\/([0-9a-f-]{36})\/contributions\/([0-9a-f-]{36})\/confirm$/i.exec(url);
  if (req.method === 'POST' && confirmMatch) {
    const a = needUser();
    if (!a) return true;
    const mem = await loadMembership(pool, confirmMatch[1], a.userId);
    if (!mem || (mem.role !== 'owner' && mem.role !== 'admin')) {
      return send(403, { error: 'Only owners or admins can confirm.' });
    }
    const { rows } = await pool.query(
      `UPDATE room_contribution SET status = 'confirmed'
       WHERE id = $1 AND room_id = $2
       RETURNING *`,
      [confirmMatch[2], confirmMatch[1]],
    );
    if (!rows[0]) return send(404, { error: 'Contribution not found.' });
    return send(200, {
      contribution: {
        id: rows[0].id,
        status: rows[0].status,
        amount_cents: Number(rows[0].amount_cents),
      },
    });
  }

  // GET /rooms/:id/leaderboard?board=consistency|progress|improved
  const boardMatch = /^\/rooms\/([0-9a-f-]{36})\/leaderboard$/i.exec(url);
  if (req.method === 'GET' && boardMatch) {
    const a = needUser();
    if (!a) return true;
    const mem = await loadMembership(pool, boardMatch[1], a.userId);
    if (!mem) return send(403, { error: 'Not a member.' });
    const row = await loadRoom(pool, boardMatch[1]);
    const q = (req.url || '').includes('?') ? (req.url || '').split('?')[1] : '';
    const params = new URLSearchParams(q);
    const board = ['consistency', 'progress', 'improved'].includes(params.get('board'))
      ? params.get('board')
      : 'consistency';

    const { rows: members } = await pool.query(
      `SELECT m.*, u.email FROM room_member m
       JOIN users u ON u.id = m.user_id
       WHERE m.room_id = $1`,
      [row.id],
    );
    const periodStart = startOfPeriod(row.frequency);
    const periodMs = periodStart.getTime();
    const fourWeeksAgo = Date.now() - 28 * 24 * 60 * 60 * 1000;
    const memberN = Math.max(1, members.length);
    const personalShare = Math.floor(Number(row.target_cents) / memberN);
    const agreed = row.agreed_cents != null
      ? Number(row.agreed_cents)
      : Math.max(1, Math.floor(personalShare / 4));

    const entries = [];
    for (const m of members) {
      const { rows: sums } = await pool.query(
        `SELECT
           COALESCE(SUM(amount_cents) FILTER (WHERE time_ms >= $3), 0)::bigint AS period_total,
           COALESCE(SUM(amount_cents), 0)::bigint AS all_total,
           COALESCE(SUM(amount_cents) FILTER (WHERE time_ms >= $4 AND time_ms < $3), 0)::bigint AS prev_total
         FROM room_contribution
         WHERE room_id = $1 AND user_id = $2`,
        [row.id, m.user_id, periodMs, fourWeeksAgo],
      );
      const periodTotal = Number(sums[0]?.period_total || 0);
      const allTotal = Number(sums[0]?.all_total || 0);
      const prevTotal = Number(sums[0]?.prev_total || 0);
      const consistency = Math.min(100, Math.round((periodTotal / Math.max(1, agreed)) * 100));
      const progress = Math.min(150, Math.round((allTotal / Math.max(1, personalShare)) * 100));
      const prevConsistency = Math.min(
        100,
        Math.round((prevTotal / Math.max(1, agreed)) * 100),
      );
      const improved = consistency - prevConsistency;
      let score = consistency;
      if (board === 'progress') score = progress;
      if (board === 'improved') score = improved;
      entries.push({
        user_id: m.user_id,
        display_name: m.appear_in_rankings
          ? displayName(m.email)
          : 'Hidden member',
        hidden: !m.appear_in_rankings,
        score,
        consistency,
        progress,
        improved,
        is_me: m.user_id === a.userId,
        title: null,
      });
    }

    entries.sort((x, y) => y.score - x.score);
    let rank = 0;
    let lastScore = null;
    for (let i = 0; i < entries.length; i++) {
      if (lastScore === null || entries[i].score !== lastScore) {
        rank = i + 1;
        lastScore = entries[i].score;
      }
      entries[i].rank = rank;
    }
    if (entries[0]) {
      entries[0].title =
        board === 'improved'
          ? 'Rising star'
          : board === 'progress'
            ? 'Progress lead'
            : 'Consistency champ';
    }
    if (entries[1]) entries[1].title = 'Strong pace';
    if (entries[2]) entries[2].title = 'On track';

    // Compact view: top 3 + me + neighbours
    const meIdx = entries.findIndex((e) => e.is_me);
    const show = new Set();
    for (let i = 0; i < Math.min(3, entries.length); i++) show.add(i);
    if (meIdx >= 0) {
      show.add(meIdx);
      if (meIdx > 0) show.add(meIdx - 1);
      if (meIdx < entries.length - 1) show.add(meIdx + 1);
    }
    const visible = [...show].sort((a, b) => a - b).map((i) => entries[i]);

    return send(200, {
      board,
      entries: visible,
      all_count: entries.length,
      team_total_cents: await roomTotals(pool, row.id),
      target_cents: Number(row.target_cents),
    });
  }

  // GET /rooms/:id/messages?since=
  const msgMatch = /^\/rooms\/([0-9a-f-]{36})\/messages$/i.exec(url);
  if (req.method === 'GET' && msgMatch) {
    const a = needUser();
    if (!a) return true;
    const mem = await loadMembership(pool, msgMatch[1], a.userId);
    if (!mem) return send(403, { error: 'Not a member.' });
    const q = (req.url || '').includes('?') ? (req.url || '').split('?')[1] : '';
    const since = new URLSearchParams(q).get('since');
    const args = [msgMatch[1]];
    let sql = `SELECT m.*, u.email FROM room_message m
               JOIN users u ON u.id = m.user_id
               WHERE m.room_id = $1 AND m.deleted_at IS NULL`;
    if (since) {
      args.push(since);
      sql += ` AND m.created_at > $${args.length}`;
    }
    sql += ` ORDER BY m.created_at ASC LIMIT 200`;
    const { rows } = await pool.query(sql, args);
    return send(200, {
      messages: rows.map((m) => ({
        id: m.id,
        user_id: m.user_id,
        display_name: displayName(m.email),
        body: m.body,
        created_at: m.created_at,
        is_me: m.user_id === a.userId,
      })),
    });
  }

  // POST /rooms/:id/messages
  if (req.method === 'POST' && msgMatch) {
    const a = needUser();
    if (!a) return true;
    const mem = await loadMembership(pool, msgMatch[1], a.userId);
    if (!mem) return send(403, { error: 'Not a member.' });
    const body = await readJson(req);
    const text = String(body.body || '').trim().slice(0, MSG_MAX_LEN);
    if (!text) return send(400, { error: 'Message required.' });
    const { rows: recent } = await pool.query(
      `SELECT created_at FROM room_message
       WHERE room_id = $1 AND user_id = $2
       ORDER BY created_at DESC LIMIT 1`,
      [msgMatch[1], a.userId],
    );
    if (recent[0] && Date.now() - new Date(recent[0].created_at).getTime() < MSG_RATE_MS) {
      return send(429, { error: 'Slow down a moment.' });
    }
    const { rows } = await pool.query(
      `INSERT INTO room_message (room_id, user_id, body)
       VALUES ($1, $2, $3) RETURNING *`,
      [msgMatch[1], a.userId, text],
    );
    return send(201, {
      message: {
        id: rows[0].id,
        user_id: a.userId,
        display_name: displayName(a.email),
        body: text,
        created_at: rows[0].created_at,
        is_me: true,
      },
    });
  }

  // DELETE /rooms/:id/messages/:mid
  const delMsg = /^\/rooms\/([0-9a-f-]{36})\/messages\/([0-9a-f-]{36})$/i.exec(url);
  if (req.method === 'DELETE' && delMsg) {
    const a = needUser();
    if (!a) return true;
    const mem = await loadMembership(pool, delMsg[1], a.userId);
    if (!mem) return send(403, { error: 'Not a member.' });
    const { rows } = await pool.query(
      `SELECT * FROM room_message WHERE id = $1 AND room_id = $2`,
      [delMsg[2], delMsg[1]],
    );
    const msg = rows[0];
    if (!msg) return send(404, { error: 'Message not found.' });
    const canDelete =
      msg.user_id === a.userId || mem.role === 'owner' || mem.role === 'admin';
    if (!canDelete) return send(403, { error: 'Cannot delete this message.' });
    await pool.query(
      `UPDATE room_message SET deleted_at = now() WHERE id = $1`,
      [msg.id],
    );
    return send(200, { ok: true });
  }

  send(404, { error: 'not found' });
  return true;
}

module.exports = { handleRooms, roomInviteLink };
