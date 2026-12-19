const crypto = require('crypto');
const nodemailer = require('nodemailer');

// ============================================================
// KONFIGURASI EMAIL (SENDCOREX)
// ============================================================
const SMTP_HOST = process.env.SMTP_HOST || 'smtp.emailsbit.com';
const SMTP_PORT = parseInt(process.env.SMTP_PORT || '588', 10);
const SMTP_USER = process.env.SMTP_USERNAME;
const SMTP_PASS = process.env.SMTP_PASSWORD;
const SMTP_FROM = process.env.SMTP_FROM || 'unilaaqi@inboxtaken.com';
const SMTP_DEBUG = process.env.SMTP_DEBUG === 'true';
const SMTP_REJECT_UNAUTHORIZED = process.env.SMTP_REJECT_UNAUTHORIZED === 'true';

if (!SMTP_USER || !SMTP_PASS) {
  console.error('❌ FATAL: SMTP_USERNAME dan SMTP_PASSWORD wajib di-set di Environment Variables.');
  process.exit(1);
}

// ============================================================
// SETUP TRANSPORTER
// ============================================================
const transporter = nodemailer.createTransport({
  host: SMTP_HOST,
  port: SMTP_PORT,
  secure: false,       // Wajib false untuk STARTTLS (port 588)
  requireTLS: true,    // Memaksa koneksi dienkripsi via STARTTLS
  auth: {
    user: SMTP_USER,
    pass: SMTP_PASS,
  },
  connectionTimeout: 15000, // Toleransi 15 detik agar tidak langsung timeout
  greetingTimeout: 10000,
  socketTimeout: 20000,
  tls: {
    rejectUnauthorized: SMTP_REJECT_UNAUTHORIZED,
    minVersion: 'TLSv1.2'
  },
  // Nonaktif secara default agar isi email & kode OTP tidak tercetak di log produksi
  logger: SMTP_DEBUG,
  debug: SMTP_DEBUG
});

// Verifikasi koneksi saat server menyala
transporter.verify((error, success) => {
  if (error) {
    console.error('⚠️  SMTP transporter verification failed!');
    console.error('Detail Error:', error.message);
    if (error.code) console.error('Error Code:', error.code);
  } else {
    console.log('✅ SMTP transporter ready (EmailSbit/Sendcorex)');
  }
});

// ============================================================
// HELPER FUNCTIONS
// ============================================================

// Gunakan CSPRNG (crypto.randomInt) untuk menghasilkan OTP 6 digit yang aman
const generateResetCode = () => {
  return crypto.randomInt(100000, 1000000).toString();
};

const escapeHtml = (value) =>
  String(value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');

const formatRecipientName = (recipientName) => {
  const trimmed = typeof recipientName === 'string' ? recipientName.trim() : '';
  return escapeHtml(trimmed || 'Admin');
};

// HTML Template untuk Reset Password
const sendResetCodeEmail = async (toEmail, code, recipientName) => {
  const safeName = formatRecipientName(recipientName);
  const mailOptions = {
    from: `"JTE Air Quality Index" <${SMTP_FROM}>`,
    to: toEmail,
    subject: 'Kode Reset Password - JTE Air Quality Index',
    html: `
      <div style="font-family: Arial, sans-serif; max-width: 600px; margin: 0 auto; padding: 20px;">
        <div style="background: linear-gradient(135deg, #0066CC, #3388FF); padding: 24px; border-radius: 10px 10px 0 0; text-align: center;">
          <h1 style="color: white; margin: 0;">JTE Air Quality Index</h1>
        </div>
        <div style="background: #f8f9fa; padding: 30px; border-radius: 0 0 10px 10px; border: 1px solid #e9ecef;">
          <h2 style="color: #212529; margin-top: 0;">Reset Password</h2>
          <p style="color: #495057; font-size: 16px;">Halo <strong>${safeName}</strong>,</p>
          <p style="color: #495057; font-size: 16px;">Kode verifikasi reset password Anda:</p>
          <div style="background: #0066CC; color: white; font-size: 36px; font-weight: bold; text-align: center; padding: 24px; border-radius: 10px; letter-spacing: 10px; margin: 24px 0;">
            ${code}
          </div>
          <p style="color: #6C757D; font-size: 14px;">Kode ini berlaku selama <strong>15 menit</strong>.</p>
          <p style="color: #6C757D; font-size: 14px;">Jika Anda tidak merasa melakukan permintaan reset password, abaikan email ini.</p>
        </div>
      </div>
    `,
  };

  return await transporter.sendMail(mailOptions);
};

// HTML Template untuk Perubahan Email
const sendEmailChangeCodeEmail = async (toEmail, code, recipientName) => {
  const safeName = formatRecipientName(recipientName);
  const mailOptions = {
    from: `"JTE Air Quality Index" <${SMTP_FROM}>`,
    to: toEmail,
    subject: 'Kode Verifikasi Perubahan Email - JTE Air Quality Index',
    html: `
      <div style="font-family: Arial, sans-serif; max-width: 600px; margin: 0 auto; padding: 20px;">
        <div style="background: linear-gradient(135deg, #0066CC, #3388FF); padding: 24px; border-radius: 10px 10px 0 0; text-align: center;">
          <h1 style="color: white; margin: 0;">JTE Air Quality Index</h1>
        </div>
        <div style="background: #f8f9fa; padding: 30px; border-radius: 0 0 10px 10px; border: 1px solid #e9ecef;">
          <h2 style="color: #212529; margin-top: 0;">Verifikasi Perubahan Email</h2>
          <p style="color: #495057; font-size: 16px;">Halo <strong>${safeName}</strong>,</p>
          <p style="color: #495057; font-size: 16px;">Kode verifikasi perubahan email Anda:</p>
          <div style="background: #0066CC; color: white; font-size: 36px; font-weight: bold; text-align: center; padding: 24px; border-radius: 10px; letter-spacing: 10px; margin: 24px 0;">
            ${code}
          </div>
          <p style="color: #6C757D; font-size: 14px;">Kode ini berlaku selama <strong>15 menit</strong>.</p>
          <p style="color: #6C757D; font-size: 14px;">Jika Anda tidak merasa melakukan perubahan email, segera hubungi administrator.</p>
        </div>
      </div>
    `,
  };

  return await transporter.sendMail(mailOptions);
};

module.exports = {
  generateResetCode,
  sendResetCodeEmail,
  sendEmailChangeCodeEmail,
};
