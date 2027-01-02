const mongoose = require('mongoose');
const User = require('../models/User');
const Building = require('../models/Building');
const Room = require('../models/Room');
const IoTDevice = require('../models/IoTDevice');
const ChangeHistory = require('../models/ChangeHistory');
const { hashPassword, isNonEmptyString } = require('../utils/auth');
const { buildConflictPayload } = require('../utils/concurrency');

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

function formatAdminUserResponse(userDoc) {
  return {
    _id: userDoc._id,
    id: userDoc._id,
    name: (userDoc.name || '').trim(),
    adminId: userDoc.adminId || '',
    username: userDoc.username,
    email: userDoc.email || '',
    role: userDoc.role,
    isActive: Boolean(userDoc.isActive),
    createdAt: userDoc.createdAt,
    lastLogin: userDoc.lastLogin || null,
  };
}

function normalizeExpectedOriginal(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  return {
    hasName: Object.prototype.hasOwnProperty.call(raw, 'name'),
    name: raw.name != null ? String(raw.name).trim() : '',
    hasAdminId: Object.prototype.hasOwnProperty.call(raw, 'adminId'),
    adminId: raw.adminId != null ? String(raw.adminId).trim() : '',
    hasUsername: Object.prototype.hasOwnProperty.call(raw, 'username'),
    username: raw.username != null ? String(raw.username).trim() : '',
    hasEmail: Object.prototype.hasOwnProperty.call(raw, 'email'),
    email: raw.email != null ? String(raw.email).trim().toLowerCase() : '',
    hasRole: Object.prototype.hasOwnProperty.call(raw, 'role'),
    role: raw.role != null ? String(raw.role).trim() : '',
    hasIsActive: Object.prototype.hasOwnProperty.call(raw, 'isActive'),
    isActive: Boolean(raw.isActive),
  };
}

function matchesExpectedOriginal(userDoc, expected) {
  if (!expected) return true;
  if (expected.hasName && (userDoc.name || '').trim() !== expected.name) return false;
  if (expected.hasAdminId && (userDoc.adminId || '').trim() !== expected.adminId) return false;
  if (expected.hasUsername && (userDoc.username || '').trim() !== expected.username) return false;
  if (expected.hasEmail && (userDoc.email || '').trim().toLowerCase() !== expected.email) return false;
  if (expected.hasRole && userDoc.role !== expected.role) return false;
  if (expected.hasIsActive && Boolean(userDoc.isActive) !== expected.isActive) return false;
  return true;
}

function buildAdminCasFilter(userDoc, expected) {
  const filter = {
    _id: userDoc._id,
    role: expected?.hasRole ? expected.role : userDoc.role,
    isActive: expected?.hasIsActive ? expected.isActive : Boolean(userDoc.isActive),
    username: expected?.hasUsername ? expected.username : userDoc.username,
    tokenVersion: userDoc.tokenVersion ?? 0,
  };

  const expectedName = expected?.hasName ? expected.name : (userDoc.name || '').trim();
  const expectedEmail = expected?.hasEmail
    ? expected.email
    : (userDoc.email || '').trim().toLowerCase();
  const expectedAdminId = expected?.hasAdminId
    ? expected.adminId
    : (userDoc.adminId || '').trim();

  const andClauses = [];
  if (expectedName === '') {
    andClauses.push({ $or: [{ name: '' }, { name: null }, { name: { $exists: false } }] });
  } else {
    filter.name = expectedName;
  }

  if (expectedEmail === '') {
    andClauses.push({ $or: [{ email: '' }, { email: null }, { email: { $exists: false } }] });
  } else {
    filter.email = expectedEmail;
  }

  if (expectedAdminId === '') {
    andClauses.push({
      $or: [{ adminId: '' }, { adminId: null }, { adminId: { $exists: false } }],
    });
  } else {
    filter.adminId = expectedAdminId;
  }

  if (andClauses.length > 0) {
    filter.$and = andClauses;
  }
  return filter;
}

// PUT /api/admin-users/:id — Super Admin mengedit username, email, dan (opsional) password admin
const updateAdminUser = async (req, res) => {
  try {
    const { id } = req.params;
    const { name, adminId, username, email, password, expectedOriginal } = req.body || {};
    const expected = normalizeExpectedOriginal(expectedOriginal);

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

    const oldName = (target.name || '').trim();
    const oldDisplayName = oldName || target.username;
    const oldAdminId = (target.adminId || '').trim();
    const oldEmail = (target.email || '').trim().toLowerCase();
    const nameChanged = trimmedName !== oldName;
    const adminIdChanged = trimmedAdminId !== oldAdminId;
    const usernameChanged = trimmedUsername !== target.username;
    const emailChanged = normalizedEmail !== oldEmail;

    const roleOrStatusChangedSinceOpen =
      Boolean(expected) &&
      ((expected.hasRole && target.role !== expected.role) ||
        (expected.hasIsActive && Boolean(target.isActive) !== expected.isActive));

    // Opsi A: bila tidak ada perubahan password dan seluruh data target sudah sama persis
    // dengan kondisi di database (serta role/status tidak berubah), anggap sukses tanpa
    // mencabut sesi lagi.
    if (
      !hasNewPassword &&
      !nameChanged &&
      !adminIdChanged &&
      !usernameChanged &&
      !emailChanged &&
      !roleOrStatusChangedSinceOpen
    ) {
      return res.json({
        success: true,
        noChanges: true,
        sessionRevoked: false,
        message: 'Data akun admin sudah sesuai dengan versi terbaru.',
        user: formatAdminUserResponse(target),
      });
    }

    // Fast-path compare-and-swap tanpa menambah field ERD:
    // cek apakah nilai awal (name, adminId, username, email, role, isActive) masih sama
    if (expected && !matchesExpectedOriginal(target, expected)) {
      return res.status(409).json(
        buildConflictPayload({
          entityLabel: 'akun admin',
          latestData: formatAdminUserResponse(target),
        })
      );
    }

    if (adminIdChanged) {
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

    if (usernameChanged) {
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

    if (emailChanged) {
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

    // Jika Super Admin hanya mengubah ID akun (adminId), jangan cabut sesi / force logout
    // karena ID akun tidak ditampilkan di sisi admin biasa.
    const shouldRevokeSession =
      nameChanged || usernameChanged || emailChanged || hasNewPassword;

    const setFields = {
      name: trimmedName,
      adminId: trimmedAdminId,
      username: trimmedUsername,
      email: normalizedEmail,
    };
    if (usernameChanged) {
      setFields.hasChangedUsername = false;
    }
    if (emailChanged) {
      setFields.hasChangedEmail = false;
    }
    if (hasNewPassword) {
      setFields.password = await hashPassword(password);
      setFields.hasChangedPassword = false;
    }
    if (shouldRevokeSession) {
      setFields.tokenVersion = (target.tokenVersion ?? 0) + 1;
    }

    const casFilter = buildAdminCasFilter(target, expected);
    const updatedTarget = await User.findOneAndUpdate(
      casFilter,
      { $set: setFields },
      { new: true }
    );

    if (!updatedTarget) {
      const latestUser = await User.findById(id);
      if (!latestUser || !ADMIN_ROLES.includes(latestUser.role)) {
        return res.status(404).json({
          success: false,
          message: 'Akun admin tidak ditemukan karena telah dihapus',
        });
      }
      const latestMatchesTarget =
        !hasNewPassword &&
        trimmedName === (latestUser.name || '').trim() &&
        trimmedAdminId === (latestUser.adminId || '').trim() &&
        trimmedUsername === latestUser.username &&
        normalizedEmail === (latestUser.email || '').trim().toLowerCase() &&
        (!expected ||
          ((!expected.hasRole || latestUser.role === expected.role) &&
            (!expected.hasIsActive || Boolean(latestUser.isActive) === expected.isActive)));

      if (latestMatchesTarget) {
        return res.json({
          success: true,
          noChanges: true,
          sessionRevoked: false,
          message: 'Data akun admin sudah sesuai dengan versi terbaru.',
          user: formatAdminUserResponse(latestUser),
        });
      }

      return res.status(409).json(
        buildConflictPayload({
          entityLabel: 'akun admin',
          latestData: formatAdminUserResponse(latestUser),
        })
      );
    }

    const newDisplayName = (updatedTarget.name || '').trim() || updatedTarget.username;
    if (shouldRevokeSession) {
      const onlyPasswordChanged =
        hasNewPassword && !nameChanged && !usernameChanged && !emailChanged;
      const revokeReason = onlyPasswordChanged ? 'admin-reset-password' : 'admin-updated';
      emitSessionRevoked(req, updatedTarget._id, updatedTarget.tokenVersion, revokeReason);
    }
    emitAdminUsersUpdated(req, {
      action: 'updated',
      userId: updatedTarget._id.toString(),
      name: newDisplayName,
      adminId: updatedTarget.adminId || '',
      nameChanged: oldDisplayName !== newDisplayName || oldAdminId !== trimmedAdminId,
    });

    res.json({
      success: true,
      sessionRevoked: shouldRevokeSession,
      message: `Akun admin "${updatedTarget.username}" berhasil diperbarui`,
      user: formatAdminUserResponse(updatedTarget),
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