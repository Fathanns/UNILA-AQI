const express = require('express');
const router = express.Router();

const {
  listAdminUsers,
  createAdminUser,
  updateAdminUser,
  toggleAdminStatus,
  resetAdminPassword,
  forceLogoutAdmin,
  deleteAdminUser,
} = require('../controllers/adminUserController');
const { authMiddleware, superAdminMiddleware } = require('../middleware/authMiddleware');

// Seluruh endpoint manajemen admin hanya dapat diakses oleh Super Admin.
router.use(authMiddleware, superAdminMiddleware);

router.get('/', listAdminUsers);
router.post('/', createAdminUser);
router.put('/:id', updateAdminUser);
router.put('/:id/status', toggleAdminStatus);
router.put('/:id/reset-password', resetAdminPassword);
router.post('/:id/force-logout', forceLogoutAdmin);
router.delete('/:id', deleteAdminUser);

module.exports = router;