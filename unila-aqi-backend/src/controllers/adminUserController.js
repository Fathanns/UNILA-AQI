const mongoose = require('mongoose');
const User = require('../models/User');
const Building = require('../models/Building');
const Room = require('../models/Room');
const IoTDevice = require('../models/IoTDevice');
const ChangeHistory = require('../models/ChangeHistory');
const { hashPassword, isNonEmptyString } = require('../utils/auth');

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const PASSWORD_COMPLEXITY_REGEX = /^(?=.*[a-zA-Z])(?=.*\d)/;
const WHITESPACE_REGEX = /\s/;
const ADMIN_ROLES = ['super_admin', 'admin'];

const SAFE_USER_SELECT =
  '-password -resetPasswordCode -resetPasswordCodeExpiry -resetPasswordAttempts -emailChangeCode -emailChangeCodeExpiry -emailChangeAttempts';

function emitSessionRevoked(req, userId, tokenVersion, reason) {
  const io = req.app.get('socketio');
  if (!io) return;
  io.emit('admin-password-changed', {
    userId: userId.toString(),
    tokenVersion,
    reason,
    timestamp: new Date().toISOString(),
  });
}

function emitAdminUsersUpdated(req, payload) {
  const io = req.app.get('socketio');
  if (!io) return;
  io.to('admins').emit('admin-users-updated', {
    ...payload,
    timestamp: new Date().toISOString(),
  });
}

// GET /api/admin-users — Daftar seluruh akun super_admin & admin
const listAdminUsers = async (req, res) => {
  try {
    const users = await User.find({ role: { $in: ADMIN_ROLES } })
      .select(SAFE_USER_SELECT)
      .sort({ createdAt: -1 })
      .lean();

    // Urutkan super_admin selalu di paling atas
    users.sort((a, b) => {
      if (a.role === 'super_admin' && b.role !== 'super_admin') return -1;
      if (b.role === 'super_admin' && a.role !== 'super_admin') return 1;
      return new Date(b.createdAt) - new Date(a.createdAt);
    });

    res.json({
      success: true,
      count: users.length,
      users,
    });
  } catch (error) {
    console.error('List admin users error:', error);
    res.status(500).json({
      success: false,
      message: 'Gagal memuat daftar akun admin',
    });
  }
};

// POST /api/admin-users — Super Admin membuat akun admin baru
const createAdminUser = async (req, res) => {
  try {
    const { name, adminId, username, email, password } = req.body || {};

    if (
      !isNonEmptyString(name) ||
      !isNonEmptyString(adminId) ||
      !isNonEmptyString(username) ||
      !isNonEmptyString(email) ||
      !isNonEmptyString(password)
    ) {
      return res.status(400).json({
        success: false,
        message: 'Nama, ID akun, username, email, dan password wajib diisi',
      });
    }

    if (WHITESPACE_REGEX.test(adminId)) {
      return res.status(400).json({
        success: false,
        message: 'ID akun tidak boleh mengandung spasi',
      });
    }

    if (WHITESPACE_REGEX.test(username)) {
      return res.status(400).json({
        success: false,
        message: 'Username tidak boleh mengandung spasi',
      });
    }

    const trimmedName = name.trim();
    const trimmedAdminId = adminId.trim();
    const trimmedUsername = username.trim();
    const normalizedEmail = email.trim().toLowerCase();

    if (trimmedName.length < 2) {
      return res.status(400).json({
        success: false,
        message: 'Nama minimal 2 karakter',
      });
    }

    if (trimmedAdminId.length < 3) {
      return res.status(400).json({
        success: false,
        message: 'ID akun minimal 3 karakter',
      });
    }

    if (trimmedUsername.length < 3) {
      return res.status(400).json({
        success: false,
        message: 'Username minimal 3 karakter',
      });
    }

    if (!EMAIL_REGEX.test(normalizedEmail)) {
      return res.status(400).json({
        success: false,
        message: 'Format email tidak valid',
      });
    }

    if (password.length < 8 || !PASSWORD_COMPLEXITY_REGEX.test(password)) {
      return res.status(400).json({
        success: false,
        message: 'Password minimal 8 karakter dan mengandung kombinasi huruf serta angka',
      });
    }

    const existingAdminId = await User.findOne({ adminId: trimmedAdminId });
    if (existingAdminId) {
      return res.status(409).json({
        success: false,
        message: 'ID akun sudah digunakan',
      });
    }

    const existingUsername = await User.findOne({ username: trimmedUsername });
    if (existingUsername) {
      return res.status(409).json({
        success: false,
        message: 'Username sudah digunakan',
      });
    }

    const existingEmail = await User.findOne({ email: normalizedEmail });
    if (existingEmail) {
      return res.status(409).json({
        success: false,
        message: 'Email sudah digunakan oleh akun lain',
      });
    }

    const hashedPassword = await hashPassword(password);
    const newAdmin = new User({
      name: trimmedName,
      adminId: trimmedAdminId,
      username: trimmedUsername,
      email: normalizedEmail,
      password: hashedPassword,
      role: 'admin',
      isActive: true,
      tokenVersion: 0,
      createdBy: req.user.id,
      hasChangedUsername: false,
      hasChangedPassword: false,
      hasChangedEmail: false,
    });

    await newAdmin.save();

    emitAdminUsersUpdated(req, {
      action: 'created',
      userId: newAdmin._id.toString(),
      name: newAdmin.name,
      nameChanged: false,
    });

    res.status(201).json({
      success: true,
      message: `Akun admin "${trimmedUsername}" berhasil dibuat`,
      user: {
        _id: newAdmin._id,
        id: newAdmin._id,
        name: newAdmin.name,
        adminId: newAdmin.adminId || '',
        username: newAdmin.username,
        email: newAdmin.email,
        role: newAdmin.role,
        isActive: newAdmin.isActive,
        createdAt: newAdmin.createdAt,
        lastLogin: newAdmin.lastLogin || null,
      },
    });
  } catch (error) {
    console.error('Create admin user error:', error);
    if (error.code === 11000) {
      const dupField = Object.keys(error.keyPattern || {})[0];
      return res.status(409).json({
        success: false,
        message:
          dupField === 'adminId'
            ? 'ID akun sudah digunakan'
            : 'ID akun, username, atau email sudah terdaftar',
      });
    }
    res.status(500).json({
      success: false,
      message: 'Gagal membuat akun admin',
    });
  }
};

// PUT /api/admin-users/:id — Super Admin mengedit username, email, dan (opsional) password admin
const updateAdminUser = async (req, res) => {
  try {
    const { id } = req.params;
    const { name, adminId, username, email, password } = req.body || {};

    if (!mongoose.Types.ObjectId.isValid(id)) {
      return res.status(400).json({ success: false, message: 'ID akun tidak valid' });
    }

    if (id === req.user.id) {
      return res.status(403).json({
        success: false,
        message: 'Gunakan menu Edit Profile Admin untuk mengubah akun Anda sendiri',
      });
    }

    const target = await User.findById(id);
    if (!target || !ADMIN_ROLES.includes(target.role)) {
      return res.status(404).json({ success: false, message: 'Akun admin tidak ditemukan' });
    }

    if (target.role === 'super_admin') {
      return res.status(403).json({
        success: false,
        message: 'Akun Super Admin tidak dapat diubah dari menu ini',
      });
    }

    if (
      !isNonEmptyString(name) ||
      !isNonEmptyString(adminId) ||
      !isNonEmptyString(username) ||
      !isNonEmptyString(email)
    ) {
      return res.status(400).json({
        success: false,
        message: 'Nama, ID akun, username, dan email wajib diisi',
      });
    }

    if (WHITESPACE_REGEX.test(adminId)) {
      return res.status(400).json({
        success: false,
        message: 'ID akun tidak boleh mengandung spasi',
      });
    }

    if (WHITESPACE_REGEX.test(username)) {
      return res.status(400).json({
        success: false,
        message: 'Username tidak boleh mengandung spasi',
      });
    }

    const trimmedName = name.trim();
    const trimmedAdminId = adminId.trim();
    const trimmedUsername = username.trim();
    const normalizedEmail = email.trim().toLowerCase();

    if (trimmedName.length < 2) {
      return res.status(400).json({
        success: false,
        message: 'Nama minimal 2 karakter',
      });
    }

    if (trimmedAdminId.length < 3) {
      return res.status(400).json({
        success: false,
        message: 'ID akun minimal 3 karakter',
      });
    }

    if (trimmedUsername.length < 3) {
      return res.status(400).json({
        success: false,
        message: 'Username minimal 3 karakter',
      });
    }

    if (!EMAIL_REGEX.test(normalizedEmail)) {
      return res.status(400).json({
        success: false,
        message: 'Format email tidak valid',
      });
    }

    const hasNewPassword = typeof password === 'string' && password.length > 0;
    if (hasNewPassword) {
      if (password.length < 8 || !PASSWORD_COMPLEXITY_REGEX.test(password)) {
        return res.status(400).json({
          success: false,
          message: 'Password minimal 8 karakter dan mengandung kombinasi huruf serta angka',
        });
      }
    }

    if (trimmedAdminId !== (target.adminId || '').trim()) {
      const existingAdminId = await User.findOne({
        adminId: trimmedAdminId,
        _id: { $ne: target._id },
      });
      if (existingAdminId) {
        return res.status(409).json({
          success: false,
          message: 'ID akun sudah digunakan',
        });
      }
    }

    if (trimmedUsername !== target.username) {
      const existingUsername = await User.findOne({
        username: trimmedUsername,
        _id: { $ne: target._id },
      });
      if (existingUsername) {
        return res.status(409).json({
          success: false,
          message: 'Username sudah digunakan',
        });
      }
    }

    if (normalizedEmail !== (target.email || '').trim().toLowerCase()) {
      const existingEmail = await User.findOne({
        email: normalizedEmail,
        _id: { $ne: target._id },
      });
      if (existingEmail) {
        return res.status(409).json({
          success: false,
          message: 'Email sudah digunakan oleh akun lain',
        });
      }
    }

    const oldName = (target.name || '').trim();
    const oldDisplayName = oldName || target.username;
    const oldAdminId = (target.adminId || '').trim();
    const nameChanged = trimmedName !== oldName;
    const usernameChanged = trimmedUsername !== target.username;
    const emailChanged = normalizedEmail !== (target.email || '').trim().toLowerCase();
    // Jika Super Admin hanya mengubah ID akun (adminId), jangan cabut sesi / force logout
    // karena ID akun tidak ditampilkan di sisi admin biasa.
    const shouldRevokeSession =
      nameChanged || usernameChanged || emailChanged || hasNewPassword;

    target.name = trimmedName;
    target.adminId = trimmedAdminId;
    target.username = trimmedUsername;
    target.email = normalizedEmail;
    if (usernameChanged) {
      target.hasChangedUsername = false;
    }
    if (emailChanged) {
      target.hasChangedEmail = false;
    }
    if (hasNewPassword) {
      target.password = await hashPassword(password);
      target.hasChangedPassword = false;
    }
    if (shouldRevokeSession) {
      target.tokenVersion = (target.tokenVersion ?? 0) + 1;
    }
    await target.save();

    const newDisplayName = (target.name || '').trim() || target.username;
    if (shouldRevokeSession) {
      emitSessionRevoked(req, target._id, target.tokenVersion, 'admin-updated');
    }
    emitAdminUsersUpdated(req, {
      action: 'updated',
      userId: target._id.toString(),
      name: newDisplayName,
      adminId: target.adminId || '',
      nameChanged: oldDisplayName !== newDisplayName || oldAdminId !== trimmedAdminId,
    });

    res.json({
      success: true,
      message: `Akun admin "${target.username}" berhasil diperbarui`,
      user: {
        _id: target._id,
        id: target._id,
        name: (target.name || '').trim(),
        adminId: target.adminId || '',
        username: target.username,
        email: target.email,
        role: target.role,
        isActive: target.isActive,
        createdAt: target.createdAt,
        lastLogin: target.lastLogin || null,
      },
    });
  } catch (error) {
    console.error('Update admin user error:', error);
    if (error.code === 11000) {
      const dupField = Object.keys(error.keyPattern || {})[0];
      return res.status(409).json({
        success: false,
        message:
          dupField === 'adminId'
            ? 'ID akun sudah digunakan'
            : 'ID akun, username, atau email sudah terdaftar',
      });
    }
    res.status(500).json({
      success: false,
      message: 'Gagal memperbarui akun admin',
    });
  }
};

// PUT /api/admin-users/:id/status — Aktifkan / nonaktifkan akun admin
const toggleAdminStatus = async (req, res) => {
  try {
    const { id } = req.params;
    if (!mongoose.Types.ObjectId.isValid(id)) {
      return res.status(400).json({ success: false, message: 'ID akun tidak valid' });
    }

    if (id === req.user.id) {
      return res.status(403).json({
        success: false,
        message: 'Tidak dapat menonaktifkan akun Anda sendiri',
      });
    }

    const target = await User.findById(id);
    if (!target || !ADMIN_ROLES.includes(target.role)) {
      return res.status(404).json({ success: false, message: 'Akun admin tidak ditemukan' });
    }

    if (target.role === 'super_admin') {
      return res.status(403).json({
        success: false,
        message: 'Status akun Super Admin tidak dapat diubah',
      });
    }

    const nextStatus =
      typeof req.body?.isActive === 'boolean' ? req.body.isActive : !target.isActive;

    target.isActive = nextStatus;
    if (!nextStatus) {
      target.tokenVersion = (target.tokenVersion ?? 0) + 1;
    }
    await target.save();

    if (!nextStatus) {
      emitSessionRevoked(req, target._id, target.tokenVersion, 'account-disabled');
    }

    emitAdminUsersUpdated(req, {
      action: 'status-updated',
      userId: target._id.toString(),
      isActive: target.isActive,
      nameChanged: false,
    });

    res.json({
      success: true,
      message: nextStatus
        ? `Akun "${target.username}" berhasil diaktifkan`
        : `Akun "${target.username}" berhasil dinonaktifkan`,
      user: {
        _id: target._id,
        id: target._id,
        name: (target.name || '').trim(),
        adminId: target.adminId || '',
        username: target.username,
        email: target.email,
        role: target.role,
        isActive: target.isActive,
        createdAt: target.createdAt,
        lastLogin: target.lastLogin || null,
      },
    });
  } catch (error) {
    console.error('Toggle admin status error:', error);
    res.status(500).json({
      success: false,
      message: 'Gagal mengubah status akun admin',
    });
  }
};

// PUT /api/admin-users/:id/reset-password — Super Admin mereset password admin
const resetAdminPassword = async (req, res) => {
  try {
    const { id } = req.params;
    const { newPassword } = req.body || {};

    if (!mongoose.Types.ObjectId.isValid(id)) {
      return res.status(400).json({ success: false, message: 'ID akun tidak valid' });
    }

    if (!isNonEmptyString(newPassword)) {
      return res.status(400).json({
        success: false,
        message: 'Password baru wajib diisi',
      });
    }

    if (newPassword.length < 8 || !PASSWORD_COMPLEXITY_REGEX.test(newPassword)) {
      return res.status(400).json({
        success: false,
        message: 'Password minimal 8 karakter dan mengandung kombinasi huruf serta angka',
      });
    }

    const target = await User.findById(id);
    if (!target || !ADMIN_ROLES.includes(target.role)) {
      return res.status(404).json({ success: false, message: 'Akun admin tidak ditemukan' });
    }

    if (target.role === 'super_admin') {
      return res.status(403).json({
        success: false,
        message: 'Gunakan menu Edit Profile Admin untuk mengganti password Super Admin',
      });
    }

    target.password = await hashPassword(newPassword);
    target.hasChangedPassword = false;
    target.tokenVersion = (target.tokenVersion ?? 0) + 1;
    await target.save();

    emitSessionRevoked(req, target._id, target.tokenVersion, 'admin-reset-password');

    res.json({
      success: true,
      message: `Password akun "${target.username}" berhasil direset`,
    });
  } catch (error) {
    console.error('Reset admin password error:', error);
    res.status(500).json({
      success: false,
      message: 'Gagal mereset password akun admin',
    });
  }
};

// POST /api/admin-users/:id/force-logout — Paksa keluar seluruh sesi aktif admin
const forceLogoutAdmin = async (req, res) => {
  try {
    const { id } = req.params;
    if (!mongoose.Types.ObjectId.isValid(id)) {
      return res.status(400).json({ success: false, message: 'ID akun tidak valid' });
    }

    if (id === req.user.id) {
      return res.status(403).json({
        success: false,
        message: 'Gunakan tombol Logout untuk keluar dari akun Anda sendiri',
      });
    }

    const target = await User.findById(id);
    if (!target || !ADMIN_ROLES.includes(target.role)) {
      return res.status(404).json({ success: false, message: 'Akun admin tidak ditemukan' });
    }

    target.tokenVersion = (target.tokenVersion ?? 0) + 1;
    await target.save();

    emitSessionRevoked(req, target._id, target.tokenVersion, 'force-logout');

    res.json({
      success: true,
      message: `Sesi aktif akun "${target.username}" berhasil diakhiri`,
    });
  } catch (error) {
    console.error('Force logout admin error:', error);
    res.status(500).json({
      success: false,
      message: 'Gagal memaksa logout akun admin',
    });
  }
};

// DELETE /api/admin-users/:id — Hapus akun admin permanen
const deleteAdminUser = async (req, res) => {
  try {
    const { id } = req.params;
    if (!mongoose.Types.ObjectId.isValid(id)) {
      return res.status(400).json({ success: false, message: 'ID akun tidak valid' });
    }

    if (id === req.user.id) {
      return res.status(403).json({
        success: false,
        message: 'Tidak dapat menghapus akun Anda sendiri',
      });
    }

    const target = await User.findById(id);
    if (!target || !ADMIN_ROLES.includes(target.role)) {
      return res.status(404).json({ success: false, message: 'Akun admin tidak ditemukan' });
    }

    if (target.role === 'super_admin') {
      return res.status(403).json({
        success: false,
        message: 'Akun Super Admin tidak dapat dihapus',
      });
    }

    const nextTokenVersion = (target.tokenVersion ?? 0) + 1;
    const deletedUsername = target.username;
    const deletedDisplayName = (target.name || '').trim() || target.username;
    const deletedAdminId =
      typeof target.adminId === 'string' && target.adminId.trim()
        ? target.adminId.trim()
        : null;
    const deletedId = target._id;

    // Sinkronkan snapshot nama terakhir (dan adminId jika ada) sebelum akun dihapus agar
    // riwayat "Diedit oleh" dan Historis Perubahan tetap menampilkan identitas terakhir akun tersebut.
    const entitySnapshotSet = { lastEditedByName: deletedDisplayName };
    const historySnapshotSet = { editedByName: deletedDisplayName };
    if (deletedAdminId) {
      entitySnapshotSet.lastEditedByAdminId = deletedAdminId;
      historySnapshotSet.editedByAdminId = deletedAdminId;
    }

    await Promise.all([
      Building.updateMany(
        { lastEditedBy: deletedId },
        { $set: entitySnapshotSet }
      ),
      Room.updateMany(
        { lastEditedBy: deletedId },
        { $set: entitySnapshotSet }
      ),
      IoTDevice.updateMany(
        { lastEditedBy: deletedId },
        { $set: entitySnapshotSet }
      ),
      ChangeHistory.updateMany(
        { editedBy: deletedId },
        { $set: historySnapshotSet }
      ),
    ]);

    await User.findByIdAndDelete(id);
    emitSessionRevoked(req, deletedId, nextTokenVersion, 'account-deleted');
    emitAdminUsersUpdated(req, {
      action: 'deleted',
      userId: deletedId.toString(),
      nameChanged: false,
    });

    res.json({
      success: true,
      message: `Akun admin "${deletedUsername}" berhasil dihapus`,
    });
  } catch (error) {
    console.error('Delete admin user error:', error);
    res.status(500).json({
      success: false,
      message: 'Gagal menghapus akun admin',
    });
  }
};

module.exports = {
  listAdminUsers,
  createAdminUser,
  updateAdminUser,
  toggleAdminStatus,
  resetAdminPassword,
  forceLogoutAdmin,
  deleteAdminUser,
};