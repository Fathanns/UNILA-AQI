const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const bcrypt = require('bcryptjs');

// Baca JWT_SECRET secara dinamis agar aman meski modul dimuat sebelum dotenv.config().
const getJwtSecret = () => {
  const secret = process.env.JWT_SECRET ? process.env.JWT_SECRET.trim() : '';
  if (!secret) {
    throw new Error('JWT_SECRET is not configured in environment variables');
  }
  return secret;
};

// Sertakan tokenVersion dalam payload JWT agar sesi dapat dicabut seketika.
const generateToken = (userId, username, role, tokenVersion = 0) => {
  return jwt.sign(
    { id: userId, username, role, tokenVersion },
    getJwtSecret(),
    { expiresIn: '7d' }
  );
};

const hashPassword = async (password) => {
  const salt = await bcrypt.genSalt(10);
  return await bcrypt.hash(password, salt);
};

const comparePassword = async (password, hashedPassword) => {
  return await bcrypt.compare(password, hashedPassword);
};

const verifyToken = (token) => {
  try {
    return jwt.verify(token, getJwtSecret());
  } catch (error) {
    return null;
  }
};

const hashOtpCode = (code) => {
  return crypto
    .createHmac('sha256', getJwtSecret())
    .update(String(code).trim())
    .digest('hex');
};

// Gunakan timingSafeEqual untuk mencegah timing attack saat verifikasi OTP.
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

// Validasi string non-kosong untuk mencegah NoSQL injection via objek JSON.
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