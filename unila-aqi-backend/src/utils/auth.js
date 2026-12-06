const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const bcrypt = require('bcryptjs');

const JWT_SECRET = process.env.JWT_SECRET ? process.env.JWT_SECRET.trim() : '';

if (!JWT_SECRET) {
  console.error('❌ FATAL: JWT_SECRET wajib di-set di environment variables.');
  process.exit(1);
}

if (JWT_SECRET.length < 32) {
  console.warn('⚠️  JWT_SECRET sebaiknya minimal 32 karakter acak untuk keamanan optimal.');
}

// Generate JWT token (menyertakan tokenVersion untuk invalidasi sesi instan)
const generateToken = (userId, username, role, tokenVersion = 0) => {
  return jwt.sign(
    { id: userId, username, role, tokenVersion },
    JWT_SECRET,
    { expiresIn: '7d' }
  );
};

// Hash password
const hashPassword = async (password) => {
  const salt = await bcrypt.genSalt(10);
  return await bcrypt.hash(password, salt);
};

// Compare password
const comparePassword = async (password, hashedPassword) => {
  return await bcrypt.compare(password, hashedPassword);
};

// Verify JWT token
const verifyToken = (token) => {
  try {
    return jwt.verify(token, JWT_SECRET);
  } catch (error) {
    return null;
  }
};

// Hash kode OTP dengan HMAC-SHA256 sebelum disimpan ke database
const hashOtpCode = (code) => {
  return crypto
    .createHmac('sha256', JWT_SECRET)
    .update(String(code).trim())
    .digest('hex');
};

// Verifikasi kode OTP secara constant-time (tahan timing attack)
const verifyOtpCode = (providedCode, storedHash) => {
  if (typeof providedCode !== 'string' || typeof storedHash !== 'string') {
    return false;
  }
  const trimmed = providedCode.trim();
  if (!trimmed || !storedHash) {
    return false;
  }

  const computedHash = hashOtpCode(trimmed);
  const a = Buffer.from(computedHash, 'utf8');
  const b = Buffer.from(storedHash, 'utf8');

  if (a.length !== b.length) {
    return false;
  }
  return crypto.timingSafeEqual(a, b);
};

// Validasi string non-kosong untuk mencegah NoSQL injection via objek JSON
const isNonEmptyString = (value) => {
  return typeof value === 'string' && value.trim().length > 0;
};

module.exports = {
  generateToken,
  hashPassword,
  comparePassword,
  verifyToken,
  hashOtpCode,
  verifyOtpCode,
  isNonEmptyString,
};