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
 * Send a partner invite email. Returns { sent: boolean, error?: string }.
 */
async function sendPartnerInviteEmail({
  to,
  inviterEmail,
  inviteCode,
  inviteLink,
  sharingLevel,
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
  const who = inviterEmail || 'A friend';
  const subject = `${who} invited you to be an Elevate partner`;
  const text = [
    `${who} invited you to Elevate Together as a partner.`,
    '',
    `Sharing level: ${levelLabel}`,
    `Invite code: ${inviteCode}`,
    `Join link: ${inviteLink}`,
    '',
    'Open Elevate → Together → Partners → Join, then paste the code.',
    'Payees, balances and individual payments are never shared.',
    '',
    'This invite expires in 7 days.',
  ].join('\n');
  const html = `
    <div style="font-family:system-ui,sans-serif;line-height:1.5;color:#1a1a1a">
      <p><strong>${escapeHtml(who)}</strong> invited you to Elevate Together as a partner.</p>
      <p>Sharing level: <strong>${escapeHtml(levelLabel)}</strong></p>
      <p style="font-size:22px;letter-spacing:0.08em"><strong>${escapeHtml(inviteCode)}</strong></p>
      <p><a href="${escapeAttr(inviteLink)}">Open invite link</a></p>
      <p style="color:#555;font-size:14px">
        In the app: Together → Partners → Join, then paste the code.<br/>
        Payees, balances and individual payments are never shared.<br/>
        This invite expires in 7 days.
      </p>
    </div>
  `;
  try {
    await tx.sendMail({
      from: fromHeader(),
      to,
      subject,
      text,
      html,
    });
    return { sent: true };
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
