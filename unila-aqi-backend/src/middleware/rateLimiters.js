const rateLimit = require('express-rate-limit');

const buildLimiter = ({ windowMs, max, message, skipSuccessfulRequests = false }) =>
  rateLimit({
    windowMs,
    max,
    skipSuccessfulRequests,
    standardHeaders: true,
    legacyHeaders: false,
    handler: (req, res) => {
      res.status(429).json({
        success: false,
        message,
      });
    },
  });

// Login admin: maks 10 percobaan gagal per 15 menit per IP
const loginLimiter = buildLimiter({
  windowMs: 15 * 60 * 1000,
  max: 10,
  skipSuccessfulRequests: true,
  message: 'Terlalu banyak percobaan login gagal. Coba lagi dalam 15 menit.',
});

// Permintaan OTP email (forgot-password, resend-reset-code, request-email-change):
// maks 5 permintaan per 15 menit per IP untuk mencegah spam SMTP
const otpRequestLimiter = buildLimiter({
  windowMs: 15 * 60 * 1000,
  max: 5,
  message: 'Terlalu banyak permintaan kode verifikasi. Coba lagi dalam 15 menit.',
});

// Verifikasi OTP reset password: maks 10 percobaan per 15 menit per IP
const otpVerifyLimiter = buildLimiter({
  windowMs: 15 * 60 * 1000,
  max: 10,
  message: 'Terlalu banyak percobaan verifikasi kode. Coba lagi dalam 15 menit.',
});

// Registrasi admin awal: maks 5 percobaan per jam per IP
const registerLimiter = buildLimiter({
  windowMs: 60 * 60 * 1000,
  max: 5,
  message: 'Terlalu banyak permintaan registrasi. Coba lagi nanti.',
});

// Force refresh publik: maks 15 kali per menit per IP (aman untuk pull-to-refresh normal,
// tetapi mencegah banjir request ke simulator IoT)
const forceRefreshLimiter = buildLimiter({
  windowMs: 60 * 1000,
  max: 15,
  message: 'Terlalu sering memuat ulang data. Tunggu sebentar lalu coba lagi.',
});

module.exports = {
  loginLimiter,
  otpRequestLimiter,
  otpVerifyLimiter,
  registerLimiter,
  forceRefreshLimiter,
};