const express = require('express');
const router = express.Router();

const {
  registerAdmin,
  login,
  logout,
  getProfile,
  checkAdminRegistered,
  updateProfile,
  changePassword,
  requestPasswordReset,
  resetPasswordWithCode,
  resendResetCode,
  requestEmailChangeCode,
  confirmEmail,
} = require('../controllers/authController');

const { authMiddleware } = require('../middleware/authMiddleware');
const {
  loginLimiter,
  otpRequestLimiter,
  otpVerifyLimiter,
  registerLimiter,
} = require('../middleware/rateLimiters');

// Public routes (dengan rate limiting pada endpoint sensitif)
router.get('/check-admin', checkAdminRegistered);
router.post('/register-admin', registerLimiter, registerAdmin);
router.post('/login', loginLimiter, login);

router.post('/forgot-password', otpRequestLimiter, requestPasswordReset);
router.post('/reset-password', otpVerifyLimiter, resetPasswordWithCode);
router.post('/resend-reset-code', otpRequestLimiter, resendResetCode);

// Protected routes
router.post('/logout', authMiddleware, logout);
router.get('/profile', authMiddleware, getProfile);
router.put('/profile', authMiddleware, updateProfile);
router.put('/change-password', authMiddleware, changePassword);
router.put('/confirm-email', authMiddleware, confirmEmail);

// Verifikasi email baru (protected + rate limit pengiriman OTP)
router.post('/request-email-change', authMiddleware, otpRequestLimiter, requestEmailChangeCode);

module.exports = router;