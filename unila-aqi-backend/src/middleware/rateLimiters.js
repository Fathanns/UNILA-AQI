const rateLimit = require('express-rate-limit');

const formatRemainingTime = (remainingSeconds) => {
  const safeSeconds = Math.max(1, Math.ceil(remainingSeconds));
  const minutes = Math.floor(safeSeconds / 60);
  const seconds = safeSeconds % 60;
  return `${String(minutes).padStart(2, '0')}:${String(seconds).padStart(2, '0')}`;
};

const buildLimiter = ({ windowMs, max, message, skipSuccessfulRequests = false }) =>
  rateLimit({
    windowMs,
    max,
    skipSuccessfulRequests,
    standardHeaders: true,
    legacyHeaders: false,
    handler: (req, res, _next, options) => {
      const resetTime = req.rateLimit?.resetTime;
      const remainingMs = resetTime
        ? Math.max(0, new Date(resetTime).getTime() - Date.now())
        : options.windowMs;
      const remainingSeconds = Math.max(1, Math.ceil(remainingMs / 1000));
      const formattedTime = formatRemainingTime(remainingSeconds);

      res.status(429).json({
        success: false,
        message: `${message} Sisa waktu ${formattedTime}.`,
        retryAfterSeconds: remainingSeconds,
      });
    },
  });

// Login admin: maks 10 percobaan gagal per 15 menit per IP
const loginLimiter = buildLimiter({
  windowMs: 15 * 60 * 1000,
  max: 10,
  skipSuccessfulRequests: true,
  message: 'Terlalu banyak percobaan login gagal.',
});

// Permintaan OTP email (forgot-password, resend-reset-code, request-email-change):
// maks 5 permintaan per 15 menit per IP untuk mencegah spam SMTP
const otpRequestLimiter = buildLimiter({
  windowMs: 15 * 60 * 1000,
  max: 5,
  message: 'Terlalu banyak permintaan kode verifikasi.',
});

// Verifikasi OTP reset password: maks 10 percobaan per 15 menit per IP
const otpVerifyLimiter = buildLimiter({
  windowMs: 15 * 60 * 1000,
  max: 10,
  message: 'Terlalu banyak percobaan verifikasi kode.',
});

// Registrasi admin awal: maks 5 percobaan per jam per IP
const registerLimiter = buildLimiter({
  windowMs: 60 * 60 * 1000,
  max: 5,
  message: 'Terlalu banyak permintaan registrasi.',
});

// Force refresh publik: maks 15 kali per menit per IP (aman untuk pull-to-refresh normal,
// tetapi mencegah banjir request ke simulator IoT)
const forceRefreshLimiter = buildLimiter({
  windowMs: 60 * 1000,
  max: 15,
  message: 'Terlalu sering memuat ulang data.',
});

module.exports = {
  loginLimiter,
  otpRequestLimiter,
  otpVerifyLimiter,
  registerLimiter,
  forceRefreshLimiter,
};