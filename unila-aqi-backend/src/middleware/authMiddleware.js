const User = require('../models/User');
const { verifyToken } = require('../utils/auth');

const authMiddleware = async (req, res, next) => {
  // Ambil Bearer token secara ketat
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
    // Verifikasi signature dan masa berlaku JWT
    const decoded = verifyToken(token);

    if (!decoded || !decoded.id) {
      return res.status(401).json({
        success: false,
        message: 'Invalid or expired token.'
      });
    }

    // Cek status akun & tokenVersion di database agar token yang dicabut langsung ditolak
    const user = await User.findById(decoded.id).select('username role isActive tokenVersion');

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

    // Gunakan role & username terbaru dari database
    req.user = {
      id: user._id.toString(),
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

const adminMiddleware = (req, res, next) => {
  if (!req.user || req.user.role !== 'admin') {
    return res.status(403).json({
      success: false,
      message: 'Access denied. Admin only.'
    });
  }
  next();
};

module.exports = { authMiddleware, adminMiddleware };