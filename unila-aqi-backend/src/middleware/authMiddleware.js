const User = require('../models/User');
const { verifyToken } = require('../utils/auth');

const authMiddleware = async (req, res, next) => {
  const authHeader = req.header('Authorization');
  const token =
    typeof authHeader === 'string' && authHeader.startsWith('Bearer ')
      ? authHeader.slice(7).trim()
      : null;

  if (!token) {
    return res.status(401).json({
      success: false,
      message: 'Access denied. No token provided.'
    });
  }

  try {
    const decoded = verifyToken(token);

    if (!decoded || !decoded.id) {
      return res.status(401).json({
        success: false,
        message: 'Invalid or expired token.'
      });
    }

    // Cek status akun dan tokenVersion di database agar token yang dicabut langsung ditolak.
    const user = await User.findById(decoded.id).select(
      'name adminId username role isActive tokenVersion'
    );

    if (!user || !user.isActive) {
      return res.status(401).json({
        success: false,
        message: 'Session invalid or account disabled.'
      });
    }

    const tokenVersion = decoded.tokenVersion ?? 0;
    const currentVersion = user.tokenVersion ?? 0;

    if (tokenVersion !== currentVersion) {
      return res.status(401).json({
        success: false,
        message: 'Session expired. Please login again.'
      });
    }

    // Isi req.user dari database agar perubahan nama, role, atau username langsung berlaku.
    const trimmedName = (user.name || '').trim();
    const trimmedAdminId = typeof user.adminId === 'string' ? user.adminId.trim() : '';
    req.user = {
      id: user._id.toString(),
      name: trimmedName,
      adminId: trimmedAdminId || null,
      displayName: trimmedName || user.username,
      username: user.username,
      role: user.role,
      tokenVersion: currentVersion
    };

    next();
  } catch (error) {
    return res.status(401).json({
      success: false,
      message: 'Invalid token.'
    });
  }
};

const ADMIN_ROLES = ['admin', 'super_admin'];

const adminMiddleware = (req, res, next) => {
  if (!req.user || !ADMIN_ROLES.includes(req.user.role)) {
    return res.status(403).json({
      success: false,
      message: 'Access denied. Admin only.'
    });
  }
  next();
};

const superAdminMiddleware = (req, res, next) => {
  if (!req.user || req.user.role !== 'super_admin') {
    return res.status(403).json({
      success: false,
      message: 'Access denied. Super Admin only.'
    });
  }
  next();
};

// Endpoint publik tetap dilayani sebagai non-admin jika token tidak ada atau tidak valid.
const optionalAdminMiddleware = async (req, res, next) => {
  req.isAdmin = false;

  const authHeader = req.header('Authorization');
  const token =
    typeof authHeader === 'string' && authHeader.startsWith('Bearer ')
      ? authHeader.slice(7).trim()
      : null;

  if (!token) {
    return next();
  }

  try {
    const decoded = verifyToken(token);
    if (!decoded || !decoded.id) {
      return next();
    }

    const user = await User.findById(decoded.id).select(
      'name adminId username role isActive tokenVersion'
    );
    if (!user || !user.isActive) {
      return next();
    }

    const tokenVersion = decoded.tokenVersion ?? 0;
    const currentVersion = user.tokenVersion ?? 0;
    if (tokenVersion !== currentVersion) {
      return next();
    }

    if (ADMIN_ROLES.includes(user.role)) {
      const trimmedName = (user.name || '').trim();
      const trimmedAdminId = typeof user.adminId === 'string' ? user.adminId.trim() : '';
      req.isAdmin = true;
      req.user = {
        id: user._id.toString(),
        name: trimmedName,
        adminId: trimmedAdminId || null,
        displayName: trimmedName || user.username,
        username: user.username,
        role: user.role,
        tokenVersion: currentVersion
      };
    }
  } catch (_) {
    req.isAdmin = false;
  }

  return next();
};

module.exports = {
  authMiddleware,
  adminMiddleware,
  superAdminMiddleware,
  optionalAdminMiddleware
};