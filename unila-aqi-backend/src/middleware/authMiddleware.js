const User = require('../models/User');
const { verifyToken } = require('../utils/auth');

function extractBearerToken(authHeader) {
  if (typeof authHeader !== 'string' || !authHeader.startsWith('Bearer ')) {
    return null;
  }
  const token = authHeader.slice(7).trim();
  return token || null;
}

/**
 * Verifikasi JWT (signature, expiry, isActive, dan tokenVersion di database).
 * Mengembalikan `{ user, message }` tanpa langsung menulis respons HTTP
 * sehingga bisa dipakai ulang oleh middleware Express maupun handshake Socket.IO.
 */
async function resolveUserFromToken(token) {
  if (typeof token !== 'string' || !token.trim()) {
    return { user: null, message: 'Access denied. No token provided.' };
  }

  try {
    const decoded = verifyToken(token.trim());

    if (!decoded || !decoded.id) {
      return { user: null, message: 'Invalid or expired token.' };
    }

    const user = await User.findById(decoded.id).select('username role isActive tokenVersion');

    if (!user || !user.isActive) {
      return { user: null, message: 'Session invalid or account disabled.' };
    }

    const tokenVersion = decoded.tokenVersion ?? 0;
    const currentVersion = user.tokenVersion ?? 0;

    if (tokenVersion !== currentVersion) {
      return { user: null, message: 'Session expired. Please login again.' };
    }

    return {
      user: {
        id: user._id.toString(),
        username: user.username,
        role: user.role,
        tokenVersion: currentVersion,
      },
      message: null,
    };
  } catch (error) {
    return { user: null, message: 'Invalid token.' };
  }
}

const authMiddleware = async (req, res, next) => {
  const token = extractBearerToken(req.header('Authorization'));

  if (!token) {
    return res.status(401).json({
      success: false,
      message: 'Access denied. No token provided.',
    });
  }

  const { user, message } = await resolveUserFromToken(token);
  if (!user) {
    return res.status(401).json({
      success: false,
      message,
    });
  }

  req.user = user;
  next();
};

/**
 * Middleware opsional untuk endpoint publik yang perilakunya berbeda bagi admin
 * (mis. menampilkan ruangan dengan `isVisibleOnDashboard: false`).
 * Tidak pernah mengembalikan 401/403 agar pengunjung umum tetap dapat mengakses data publik.
 */
const optionalAdminMiddleware = async (req, res, next) => {
  req.isAdmin = false;
  const token = extractBearerToken(req.header('Authorization'));

  if (token) {
    const { user } = await resolveUserFromToken(token);
    if (user && user.role === 'admin') {
      req.user = user;
      req.isAdmin = true;
    }
  }

  next();
};

const adminMiddleware = (req, res, next) => {
  if (!req.user || req.user.role !== 'admin') {
    return res.status(403).json({
      success: false,
      message: 'Access denied. Admin only.',
    });
  }
  next();
};

module.exports = {
  authMiddleware,
  adminMiddleware,
  optionalAdminMiddleware,
  extractBearerToken,
  resolveUserFromToken,
};