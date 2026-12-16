const nodemailer = require('nodemailer');

function smtpConfigured() {
  return Boolean(
    process.env.SMTP_HOST &&
      process.env.SMTP_USER &&
      process.env.SMTP_PASS,
  );
}

function fromHeader() {
  const email = process.env.SMTP_FROM || process.env.SMTP_USER || '';
  const name = process.env.SYSTEM_FROM_NAME || 'Elevate';
  return name ? `"${name}" <${email}>` : email;
}

let _transporter;

function transporter() {
  if (_transporter) return _transporter;
  if (!smtpConfigured()) return null;
  _transporter = nodemailer.createTransport({
    host: process.env.SMTP_HOST,
    port: Number(process.env.SMTP_PORT || 587),
    secure: false,
    requireTLS: true,
    auth: {
      user: process.env.SMTP_USER,
      pass: process.env.SMTP_PASS,
    },
  });
  return _transporter;
}

/**
 * Send a partner/room invite email. Returns { sent: boolean, error?: string }.
 * kind: 'partner' | 'room'
 */
async function sendPartnerInviteEmail({
  to,
  inviterEmail,
  inviteCode,
  inviteLink,
  sharingLevel,
  kind = 'partner',
}) {
  const tx = transporter();
  if (!tx) {
    return { sent: false, error: 'SMTP is not configured.' };
  }
  const levelLabel =
    sharingLevel === 2
      ? 'Purpose totals'
      : sharingLevel === 1
        ? 'Weekly summary'
        : 'Progress';
  const who = inviterEmail || 'Someone on Elevate';
  const isRoom = kind === 'room';
  const subject = isRoom
    ? `${who} invited you to an Elevate savings room`
    : `${who} invited you to be an Elevate partner`;
  const where = isRoom
    ? 'Open Elevate → Together → Rooms → Join, then paste the code.'
    : 'Open Elevate → Together → Partners → Join, then paste the code.';
  const text = [
    isRoom
      ? `${who} invited you to an Elevate Together savings room.`
      : `${who} invited you to Elevate Together as a partner.`,
    '',
    ...(isRoom ? [] : [`Sharing level: ${levelLabel}`]),
    `Invite code: ${inviteCode}`,
    `Join link: ${inviteLink}`,
    '',
    where,
    'Payees, balances and individual payments are never shared.',
    '',
    'This invite expires in 7 days.',
    '',
    '— ElevateApp · system@elevatehub.co.ke',
  ].join('\n');
  const html = `
    <div style="font-family:system-ui,sans-serif;line-height:1.5;color:#1a1a1a;max-width:520px">
      <p><strong>${escapeHtml(who)}</strong> invited you to Elevate Together${isRoom ? ' (savings room)' : ' as a partner'}.</p>
      ${isRoom ? '' : `<p>Sharing level: <strong>${escapeHtml(levelLabel)}</strong></p>`}
      <p style="font-size:22px;letter-spacing:0.08em"><strong>${escapeHtml(inviteCode)}</strong></p>
      <p><a href="${escapeAttr(inviteLink)}">Open invite link</a></p>
      <p style="color:#555;font-size:14px">
        ${escapeHtml(where)}<br/>
        Payees, balances and individual payments are never shared.<br/>
        This invite expires in 7 days.
      </p>
      <p style="color:#888;font-size:12px">ElevateApp · system@elevatehub.co.ke</p>
    </div>
  `;
  try {
    const info = await tx.sendMail({
      from: fromHeader(),
      to,
      replyTo: process.env.SMTP_FROM || process.env.SMTP_USER,
      subject,
      text,
      html,
    });
    console.log(
      `SMTP invite sent kind=${kind} to=${to} id=${info.messageId || ''} response=${info.response || ''}`,
    );
    return { sent: true, messageId: info.messageId || null };
  } catch (e) {
    console.error('SMTP invite send failed:', e.message);
    return { sent: false, error: e.message || 'Email failed' };
  }
}

function escapeHtml(s) {
  return String(s)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function escapeAttr(s) {
  return escapeHtml(s).replace(/'/g, '&#39;');
}

module.exports = {
  smtpConfigured,
  sendPartnerInviteEmail,
};
