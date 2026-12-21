const User = require('../models/User');
const {
  generateToken,
  hashPassword,
  comparePassword,
  hashOtpCode,
  verifyOtpCode,
  isNonEmptyString,
} = require('../utils/auth');
const {
  generateResetCode,
  sendResetCodeEmail,
  sendEmailChangeCodeEmail
} = require('../utils/emailService');

const MAX_OTP_ATTEMPTS = 5;
const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const PASSWORD_COMPLEXITY_REGEX = /^(?=.*[a-zA-Z])(?=.*\d)/;
const WHITESPACE_REGEX = /\s/;
const ADMIN_ROLES = ['admin', 'super_admin'];

// Register admin (untuk pertama kali)
const registerAdmin = async (req, res) => {
  try {
    const { username, password, email } = req.body || {};

    if (!isNonEmptyString(username) || !isNonEmptyString(password)) {
      return res.status(400).json({
        success: false,
        message: 'Username and password are required'
      });
    }

    if (WHITESPACE_REGEX.test(username)) {
      return res.status(400).json({
        success: false,
        message: 'Username tidak boleh mengandung spasi'
      });
    }

    if (username.length < 3) {
      return res.status(400).json({
        success: false,
        message: 'Username minimal 3 karakter'
      });
    }

    if (password.length < 8 || !PASSWORD_COMPLEXITY_REGEX.test(password)) {
      return res.status(400).json({
        success: false,
        message: 'Password must be at least 8 characters and contain both letters and numbers'
      });
    }

    let normalizedEmail;
    if (email !== undefined && email !== null && email !== '') {
      if (typeof email !== 'string' || !EMAIL_REGEX.test(email.trim().toLowerCase())) {
        return res.status(400).json({
          success: false,
          message: 'Invalid email format'
        });
      }
      normalizedEmail = email.trim().toLowerCase();
    }

    // Check if admin / super_admin already exists
    const existingAdmin = await User.findOne({ role: { $in: ADMIN_ROLES } });
    if (existingAdmin) {
      return res.status(400).json({
        success: false,
        message: 'Admin already registered'
      });
    }

    // Create initial super admin
    const hashedPassword = await hashPassword(password);

    const admin = new User({
      username: username.trim(),
      password: hashedPassword,
      email: normalizedEmail,
      role: 'super_admin',
      tokenVersion: 0
    });

    await admin.save();

    // Generate token
    const token = generateToken(admin._id, admin.username, admin.role, admin.tokenVersion);

    res.status(201).json({
      success: true,
      message: 'Admin registered successfully',
      token,
      user: {
        id: admin._id,
        username: admin.username,
        role: admin.role,
        email: admin.email
      }
    });

  } catch (error) {
    console.error('Register error:', error);
    res.status(500).json({
      success: false,
      message: 'Server error'
    });
  }
};

// Login
const login = async (req, res) => {
  try {
    const { username, password, role } = req.body || {};

    // Validasi tipe string ketat untuk mencegah NoSQL injection
    if (!isNonEmptyString(username) || !isNonEmptyString(password)) {
      return res.status(401).json({
        success: false,
        message: 'Invalid credentials'
      });
    }

    if (role !== undefined && typeof role !== 'string') {
      return res.status(401).json({
        success: false,
        message: 'Invalid credentials'
      });
    }

    // Find user
    const user = await User.findOne({ username: username.trim() });
    if (!user) {
      return res.status(401).json({
        success: false,
        message: 'Invalid credentials'
      });
    }

    // Check if user is active
    if (!user.isActive) {
      return res.status(403).json({
        success: false,
        message: 'Account is disabled'
      });
    }

    // Check role (admin & super_admin boleh masuk melalui login admin)
    if (role) {
      const roleMatches =
        role === 'admin'
          ? ADMIN_ROLES.includes(user.role)
          : user.role === role;
      if (!roleMatches) {
        return res.status(401).json({
          success: false,
          message: 'Invalid role selection'
        });
      }
    }

    // Verify password
    const isPasswordValid = await comparePassword(password, user.password);
    if (!isPasswordValid) {
      return res.status(401).json({
        success: false,
        message: 'Invalid credentials'
      });
    }

    // Update last login
    user.lastLogin = new Date();
    await user.save();

    if (ADMIN_ROLES.includes(user.role)) {
      const io = req.app.get('socketio');
      if (io) {
        io.to('admins').emit('admin-users-updated', {
          action: 'last-login',
          userId: user._id.toString(),
          lastLogin: user.lastLogin,
          nameChanged: false,
          timestamp: new Date().toISOString(),
        });
      }
    }

    // Generate token dengan tokenVersion saat ini
    const token = generateToken(
      user._id,
      user.username,
      user.role,
      user.tokenVersion ?? 0
    );

    res.json({
      success: true,
      message: 'Login successful',
      token,
      user: {
        id: user._id,
        name: (user.name || '').trim(),
        username: user.username,
        role: user.role,
        email: user.email,
        hasChangedUsername: user.hasChangedUsername !== false,
        hasChangedPassword: user.hasChangedPassword !== false,
        hasChangedEmail: user.hasChangedEmail !== false
      }
    });

  } catch (error) {
    console.error('Login error:', error);
    res.status(500).json({
      success: false,
      message: 'Server error'
    });
  }
};

// Logout — mencabut seluruh token lama di server dengan menaikkan tokenVersion
// dan mengirim sinyal Socket.IO agar perangkat lain yang memakai akun sama langsung logout.
const logout = async (req, res) => {
  try {
    const user = await User.findById(req.user.id);
    if (user) {
      user.tokenVersion = (user.tokenVersion ?? 0) + 1;
      await user.save();

      const io = req.app.get('socketio');
      if (io) {
        io.emit('admin-password-changed', {
          userId: user._id.toString(),
          tokenVersion: user.tokenVersion,
          reason: 'logout',
          timestamp: new Date().toISOString(),
        });
      }
    }

    res.json({
      success: true,
      message: 'Logout successful'
    });
  } catch (error) {
    console.error('Logout error:', error);
    res.status(500).json({
      success: false,
      message: 'Server error'
    });
  }
};

// Get current user profile
const getProfile = async (req, res) => {
  try {
    const user = await User.findById(req.user.id).select(
      '-password -adminId -resetPasswordCode -resetPasswordCodeExpiry -resetPasswordAttempts -emailChangeCode -emailChangeCodeExpiry -emailChangeAttempts'
    );

    if (!user) {
      return res.status(404).json({
        success: false,
        message: 'User not found'
      });
    }

    res.json({
      success: true,
      user
    });

  } catch (error) {
    console.error('Get profile error:', error);
    res.status(500).json({
      success: false,
      message: 'Server error'
    });
  }
};

// Check if admin is registered (untuk frontend)
const checkAdminRegistered = async (req, res) => {
  try {
    const admin = await User.findOne({ role: { $in: ADMIN_ROLES } });

    res.json({
      success: true,
      isRegistered: !!admin
    });

  } catch (error) {
    console.error('Check admin error:', error);
    res.status(500).json({
      success: false,
      message: 'Server error'
    });
  }
};

const requestEmailChangeCode = async (req, res) => {
  try {
    const { newEmail } = req.body || {};

    if (!isNonEmptyString(newEmail)) {
      return res.status(400).json({
        success: false,
        message: 'Email baru wajib diisi'
      });
    }

    const email = newEmail.trim().toLowerCase();

    if (!EMAIL_REGEX.test(email)) {
      return res.status(400).json({
        success: false,
        message: 'Format email tidak valid'
      });
    }

    const user = await User.findById(req.user.id);

    if (!user) {
      return res.status(404).json({
        success: false,
        message: 'User not found'
      });
    }

    const currentEmail = (user.email || '').trim().toLowerCase();

    if (currentEmail === email) {
      return res.status(400).json({
        success: false,
        message: 'Email baru sama dengan email saat ini'
      });
    }

    const existingUser = await User.findOne({
      email,
      _id: { $ne: user._id }
    });

    if (existingUser) {
      return res.status(400).json({
        success: false,
        message: 'Email sudah digunakan akun lain'
      });
    }

    const code = generateResetCode();
    const expiry = new Date(Date.now() + 15 * 60 * 1000);

    user.pendingEmail = email;
    user.emailChangeCode = hashOtpCode(code);
    user.emailChangeCodeExpiry = expiry;
    user.emailChangeAttempts = 0;
    await user.save();

    try {
      await sendEmailChangeCodeEmail(email, code, (user.name || '').trim() || 'Admin');
      console.log(`✅ Email change code sent to ${email}`);
    } catch (emailError) {
      console.error('❌ Email send error:', emailError.message);

      // Rollback — hapus semua field verifikasi agar user bisa request ulang
      try {
        user.pendingEmail = undefined;
        user.emailChangeCode = undefined;
        user.emailChangeCodeExpiry = undefined;
        user.emailChangeAttempts = 0;
        await user.save();
        console.log('↩️  Email change state rolled back');
      } catch (rollbackError) {
        console.error('❌ Rollback email change failed:', rollbackError.message);
      }

      return res.status(500).json({
        success: false,
        message: 'Gagal mengirim email. Periksa koneksi server atau coba lagi.'
      });
    }

    res.json({
      success: true,
      message: 'Kode verifikasi telah dikirim ke email baru',
      email
    });
  } catch (error) {
    console.error('Request email change error:', error);
    res.status(500).json({
      success: false,
      message: 'Server error'
    });
  }
};

// Update profile (username & email)
const updateProfile = async (req, res) => {
  try {
    const { name, username, email, emailChangeCode } = req.body || {};

    if (!isNonEmptyString(username)) {
      return res.status(400).json({
        success: false,
        message: 'Username is required'
      });
    }

    if (WHITESPACE_REGEX.test(username)) {
      return res.status(400).json({
        success: false,
        message: 'Username tidak boleh mengandung spasi'
      });
    }

    if (username.length < 3) {
      return res.status(400).json({
        success: false,
        message: 'Username minimal 3 karakter'
      });
    }

    let trimmedName;
    if (name !== undefined) {
      if (!isNonEmptyString(name) || name.trim().length < 2) {
        return res.status(400).json({
          success: false,
          message: 'Nama minimal 2 karakter'
        });
      }
      trimmedName = name.trim();
    }

    if (email !== undefined && email !== null && typeof email !== 'string') {
      return res.status(400).json({
        success: false,
        message: 'Invalid email format'
      });
    }

    const user = await User.findById(req.user.id);

    if (!user) {
      return res.status(404).json({
        success: false,
        message: 'User not found'
      });
    }

    const currentEmail = (user.email || '').trim().toLowerCase();
    const requestedEmail = email !== undefined
      ? (email ? email.trim().toLowerCase() : '')
      : currentEmail;

    const emailChanged = requestedEmail !== currentEmail;

    // Validasi format email jika diisi
    if (requestedEmail && !EMAIL_REGEX.test(requestedEmail)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid email format'
      });
    }

    // Jika email berubah, wajib verifikasi kode
    if (emailChanged) {
      if (requestedEmail === '') {
        return res.status(400).json({
          success: false,
          message: 'Email baru wajib diisi'
        });
      }

      if (!isNonEmptyString(emailChangeCode)) {
        return res.status(400).json({
          success: false,
          message: 'Kode verifikasi email wajib diisi'
        });
      }

      if (!user.pendingEmail || user.pendingEmail !== requestedEmail) {
        return res.status(400).json({
          success: false,
          message: 'Silakan minta kode verifikasi untuk email baru terlebih dahulu'
        });
      }

      if (!user.emailChangeCode || !user.emailChangeCodeExpiry) {
        return res.status(400).json({
          success: false,
          message: 'Kode verifikasi tidak ditemukan. Silakan minta kode baru.'
        });
      }

      if (new Date() > new Date(user.emailChangeCodeExpiry)) {
        user.pendingEmail = undefined;
        user.emailChangeCode = undefined;
        user.emailChangeCodeExpiry = undefined;
        user.emailChangeAttempts = 0;
        await user.save();

        return res.status(400).json({
          success: false,
          message: 'Kode verifikasi sudah kedaluwarsa. Silakan minta kode baru.'
        });
      }

      if (!verifyOtpCode(emailChangeCode, user.emailChangeCode)) {
        const attempts = (user.emailChangeAttempts ?? 0) + 1;
        if (attempts >= MAX_OTP_ATTEMPTS) {
          user.pendingEmail = undefined;
          user.emailChangeCode = undefined;
          user.emailChangeCodeExpiry = undefined;
          user.emailChangeAttempts = 0;
          await user.save();

          return res.status(400).json({
            success: false,
            message: 'Terlalu banyak percobaan salah. Kode hangus, silakan minta kode baru.'
          });
        }

        user.emailChangeAttempts = attempts;
        await user.save();

        return res.status(400).json({
          success: false,
          message: 'Kode verifikasi salah'
        });
      }
    }

    const trimmedUsername = username.trim();
    const usernameChanged = trimmedUsername !== user.username;

    // Cek username unik
    if (usernameChanged) {
      const existing = await User.findOne({
        username: trimmedUsername,
        _id: { $ne: user._id }
      });

      if (existing) {
        return res.status(400).json({
          success: false,
          message: 'Username already taken'
        });
      }
    }

    const oldDisplayName = (user.name || '').trim() || user.username;
    if (trimmedName !== undefined) {
      user.name = trimmedName;
    }
    user.username = trimmedUsername;
    if (usernameChanged) {
      user.hasChangedUsername = true;
    }

    if (emailChanged) {
      user.email = requestedEmail;
      user.hasChangedEmail = true;

      // Bersihkan data verifikasi
      user.pendingEmail = undefined;
      user.emailChangeCode = undefined;
      user.emailChangeCodeExpiry = undefined;
      user.emailChangeAttempts = 0;
    } else if (email !== undefined) {
      user.email = requestedEmail;
    }

    // Segala aktivitas simpan perubahan di Edit Profil Admin mencabut sesi perangkat lain
    user.tokenVersion = (user.tokenVersion ?? 0) + 1;

    await user.save();

    const newDisplayName = (user.name || '').trim() || user.username;
    const io = req.app.get('socketio');
    if (io) {
      io.emit('admin-password-changed', {
        userId: user._id.toString(),
        tokenVersion: user.tokenVersion,
        reason: 'profile-updated',
        timestamp: new Date().toISOString()
      });
      io.to('admins').emit('admin-users-updated', {
        action: 'profile-updated',
        userId: user._id.toString(),
        name: newDisplayName,
        nameChanged: oldDisplayName !== newDisplayName,
        timestamp: new Date().toISOString()
      });
    }

    const newToken = generateToken(
      user._id,
      user.username,
      user.role,
      user.tokenVersion
    );

    res.json({
      success: true,
      message: 'Profile updated successfully',
      token: newToken,
      user: {
        id: user._id,
        name: (user.name || '').trim(),
        username: user.username,
        email: user.email,
        role: user.role,
        hasChangedUsername: user.hasChangedUsername !== false,
        hasChangedPassword: user.hasChangedPassword !== false,
        hasChangedEmail: user.hasChangedEmail !== false
      }
    });
  } catch (error) {
    console.error('Update profile error:', error);
    res.status(500).json({
      success: false,
      message: 'Server error'
    });
  }
};

// Change password
const changePassword = async (req, res) => {
  try {
    const { oldPassword, newPassword } = req.body || {};

    if (!isNonEmptyString(oldPassword) || !isNonEmptyString(newPassword)) {
      return res.status(400).json({
        success: false,
        message: 'Old and new password are required'
      });
    }

    if (newPassword.length < 8) {
      return res.status(400).json({
        success: false,
        message: 'Password must be at least 8 characters'
      });
    }

    if (!PASSWORD_COMPLEXITY_REGEX.test(newPassword)) {
      return res.status(400).json({
        success: false,
        message: 'Password must contain both letters and numbers'
      });
    }

    const user = await User.findById(req.user.id);
    if (!user) {
      return res.status(404).json({
        success: false,
        message: 'User not found'
      });
    }

    const isValid = await comparePassword(oldPassword, user.password);
    if (!isValid) {
      return res.status(401).json({
        success: false,
        message: 'Old password is incorrect'
      });
    }

    if (oldPassword === newPassword) {
      return res.status(400).json({
        success: false,
        message: 'New password must be different from old password'
      });
    }

    // Cabut semua token lama dan terbitkan token baru untuk perangkat ini
    user.password = await hashPassword(newPassword);
    user.hasChangedPassword = true;
    user.tokenVersion = (user.tokenVersion ?? 0) + 1;
    await user.save();

    const io = req.app.get('socketio');
    if (io) {
      io.emit('admin-password-changed', {
        userId: user._id.toString(),
        tokenVersion: user.tokenVersion,
        reason: 'change-password',
        timestamp: new Date().toISOString(),
      });
    }

    const newToken = generateToken(
      user._id,
      user.username,
      user.role,
      user.tokenVersion
    );

    res.json({
      success: true,
      message: 'Password changed successfully',
      token: newToken
    });
  } catch (error) {
    console.error('Change password error:', error);
    res.status(500).json({
      success: false,
      message: 'Server error'
    });
  }
};

// ============ FITUR LUPA PASSWORD ============

const GENERIC_RESET_REQUEST_MESSAGE =
  'Jika username yang Anda masukkan benar, kode verifikasi telah dikirim ke alamat email yang dikaitkan dengan akun Anda.';
const GENERIC_INVALID_OTP_MESSAGE =
  'Kode verifikasi salah atau sudah kedaluwarsa';

// 1. Request reset password (cari berdasarkan username, kirim kode ke email terkait)
const requestPasswordReset = async (req, res) => {
  try {
    const { username } = req.body || {};

    if (!isNonEmptyString(username)) {
      return res.status(400).json({
        success: false,
        message: 'Username wajib diisi',
      });
    }

    // Cari admin/super_admin dengan username tersebut (termasuk akun nonaktif)
    const user = await User.findOne({
      username: username.trim(),
      role: { $in: ADMIN_ROLES },
    });

    // Anti-enumeration: jika username tidak ditemukan atau tidak memiliki email,
    // tetap kembalikan respons sukses generik tanpa mengirim email atau mengubah DB.
    if (!user || !isNonEmptyString(user.email)) {
      return res.json({
        success: true,
        message: GENERIC_RESET_REQUEST_MESSAGE,
      });
    }

    // Generate kode 6-digit dan simpan dalam bentuk hash
    const code = generateResetCode();
    const expiry = new Date(Date.now() + 15 * 60 * 1000); // 15 menit

    user.resetPasswordCode = hashOtpCode(code);
    user.resetPasswordCodeExpiry = expiry;
    user.resetPasswordAttempts = 0;
    await user.save();

    // Kirim email
    try {
      await sendResetCodeEmail(user.email, code, (user.name || '').trim() || 'Admin');
      console.log(`✅ Reset code sent to ${user.email}`);
    } catch (emailError) {
      console.error('❌ Email send error:', emailError.message);

      // Rollback kode reset agar tidak menggantung saat email gagal.
      try {
        user.resetPasswordCode = undefined;
        user.resetPasswordCodeExpiry = undefined;
        user.resetPasswordAttempts = 0;
        await user.save();
        console.log('↩️  Reset password state rolled back');
      } catch (rollbackError) {
        console.error('❌ Rollback reset password failed:', rollbackError.message);
      }

      return res.status(500).json({
        success: false,
        message: 'Gagal mengirim email. Periksa koneksi server atau coba lagi.',
      });
    }

    res.json({
      success: true,
      message: GENERIC_RESET_REQUEST_MESSAGE,
    });
  } catch (error) {
    console.error('Request password reset error:', error);
    res.status(500).json({
      success: false,
      message: 'Server error',
    });
  }
};

// 2. Reset password dengan kode verifikasi
const resetPasswordWithCode = async (req, res) => {
  try {
    const { username, code, newPassword } = req.body || {};

    if (!isNonEmptyString(username) || !isNonEmptyString(code) || !isNonEmptyString(newPassword)) {
      return res.status(400).json({
        success: false,
        message: 'Username, kode, dan password baru wajib diisi',
      });
    }

    if (newPassword.length < 8) {
      return res.status(400).json({
        success: false,
        message: 'Password minimal 8 karakter',
      });
    }

    if (!PASSWORD_COMPLEXITY_REGEX.test(newPassword)) {
      return res.status(400).json({
        success: false,
        message: 'Password harus mengandung huruf dan angka',
      });
    }

    const user = await User.findOne({
      username: username.trim(),
      role: { $in: ADMIN_ROLES },
    });

    // Anti-enumeration: samakan pesan error saat username tidak ada maupun kode tidak tersedia
    if (!user || !user.resetPasswordCode || !user.resetPasswordCodeExpiry) {
      return res.status(400).json({
        success: false,
        message: GENERIC_INVALID_OTP_MESSAGE,
      });
    }

    if (new Date() > new Date(user.resetPasswordCodeExpiry)) {
      user.resetPasswordCode = undefined;
      user.resetPasswordCodeExpiry = undefined;
      user.resetPasswordAttempts = 0;
      await user.save();

      return res.status(400).json({
        success: false,
        message: GENERIC_INVALID_OTP_MESSAGE,
      });
    }

    if (!verifyOtpCode(code, user.resetPasswordCode)) {
      const attempts = (user.resetPasswordAttempts ?? 0) + 1;
      if (attempts >= MAX_OTP_ATTEMPTS) {
        user.resetPasswordCode = undefined;
        user.resetPasswordCodeExpiry = undefined;
        user.resetPasswordAttempts = 0;
        await user.save();

        return res.status(400).json({
          success: false,
          message: 'Terlalu banyak percobaan salah. Kode hangus, silakan minta kode baru.',
        });
      }

      user.resetPasswordAttempts = attempts;
      await user.save();

      return res.status(400).json({
        success: false,
        message: GENERIC_INVALID_OTP_MESSAGE,
      });
    }

    // Update password & cabut seluruh sesi lama
    user.password = await hashPassword(newPassword);
    user.hasChangedPassword = true;
    user.resetPasswordCode = undefined;
    user.resetPasswordCodeExpiry = undefined;
    user.resetPasswordAttempts = 0;
    user.tokenVersion = (user.tokenVersion ?? 0) + 1;
    await user.save();

    const io = req.app.get('socketio');
    if (io) {
      io.emit('admin-password-changed', {
        userId: user._id.toString(),
        tokenVersion: user.tokenVersion,
        reason: 'reset-password',
        timestamp: new Date().toISOString(),
      });
    }

    res.json({
      success: true,
      message: 'Password berhasil direset',
    });
  } catch (error) {
    console.error('Reset password error:', error);
    res.status(500).json({
      success: false,
      message: 'Server error',
    });
  }
};

// 3. Kirim ulang kode
const resendResetCode = async (req, res) => {
  try {
    const { username } = req.body || {};

    if (!isNonEmptyString(username)) {
      return res.status(400).json({
        success: false,
        message: 'Username wajib diisi',
      });
    }

    const user = await User.findOne({
      username: username.trim(),
      role: { $in: ADMIN_ROLES },
    });

    // Anti-enumeration: jika username tidak ditemukan atau belum memiliki email,
    // tetap kembalikan respons sukses generik tanpa mengirim email atau mengubah DB.
    if (!user || !isNonEmptyString(user.email)) {
      return res.json({
        success: true,
        message: GENERIC_RESET_REQUEST_MESSAGE,
      });
    }

    // Generate kode baru & simpan hash-nya
    const code = generateResetCode();
    const expiry = new Date(Date.now() + 15 * 60 * 1000);

    user.resetPasswordCode = hashOtpCode(code);
    user.resetPasswordCodeExpiry = expiry;
    user.resetPasswordAttempts = 0;
    await user.save();

    try {
      await sendResetCodeEmail(user.email, code, (user.name || '').trim() || 'Admin');
      console.log(`✅ Reset code resent to ${user.email}`);
    } catch (emailError) {
      console.error('❌ Email send error:', emailError.message);

      // Rollback kode reset agar tidak menggantung saat email gagal.
      try {
        user.resetPasswordCode = undefined;
        user.resetPasswordCodeExpiry = undefined;
        user.resetPasswordAttempts = 0;
        await user.save();
        console.log('↩️  Resend reset code state rolled back');
      } catch (rollbackError) {
        console.error('❌ Rollback resend failed:', rollbackError.message);
      }

      return res.status(500).json({
        success: false,
        message: 'Gagal mengirim email. Coba lagi nanti.',
      });
    }

    res.json({
      success: true,
      message: GENERIC_RESET_REQUEST_MESSAGE,
    });
  } catch (error) {
    console.error('Resend code error:', error);
    res.status(500).json({
      success: false,
      message: 'Server error',
    });
  }
};

// Konfirmasi bahwa alamat email pada akun sudah sesuai milik admin
const confirmEmail = async (req, res) => {
  try {
    const user = await User.findById(req.user.id);
    if (!user) {
      return res.status(404).json({
        success: false,
        message: 'User not found',
      });
    }

    user.hasChangedEmail = true;
    await user.save();

    res.json({
      success: true,
      message: 'Alamat email berhasil dikonfirmasi',
      user: {
        id: user._id,
        hasChangedUsername: user.hasChangedUsername !== false,
        hasChangedPassword: user.hasChangedPassword !== false,
        hasChangedEmail: true,
      },
    });
  } catch (error) {
    console.error('Confirm email error:', error);
    res.status(500).json({
      success: false,
      message: 'Server error',
    });
  }
};

module.exports = {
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
};