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

const loginLimiter = buildLimiter({
  windowMs: 15 * 60 * 1000,
  max: 10,
  skipSuccessfulRequests: true,
  message: 'Terlalu banyak percobaan login gagal.',
});

// Batasi permintaan OTP email per IP untuk mencegah spam SMTP.
const otpRequestLimiter = buildLimiter({
  windowMs: 15 * 60 * 1000,
  max: 5,
  message: 'Terlalu banyak permintaan kode verifikasi.',
});

const otpVerifyLimiter = buildLimiter({
  windowMs: 15 * 60 * 1000,
  max: 10,
  message: 'Terlalu banyak percobaan verifikasi kode.',
});

const registerLimiter = buildLimiter({
  windowMs: 60 * 60 * 1000,
  max: 5,
  message: 'Terlalu banyak permintaan registrasi.',
});

// Cegah banjir request ke simulator IoT tanpa mengganggu pull-to-refresh normal.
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