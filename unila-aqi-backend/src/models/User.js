const mongoose = require('mongoose');

const userSchema = new mongoose.Schema({
  name: {
    type: String,
    trim: true,
    default: ''
  },
  // Memakai sparse agar akun tanpa adminId tidak memicu bentrok indeks unique.
  adminId: {
    type: String,
    unique: true,
    sparse: true,
    default: undefined
  },
  username: {
    type: String,
    required: true,
    unique: true,
    trim: true
  },
  password: {
    type: String,
    required: true
  },
  role: {
    type: String,
    enum: ['super_admin', 'admin', 'user'],
    default: 'user'
  },
  createdBy: {
    type: mongoose.Schema.Types.ObjectId,
    ref: 'User',
    default: null
  },
  email: {
    type: String,
    trim: true,
    lowercase: true
  },
  pendingEmail: {
    type: String,
    trim: true,
    lowercase: true
  },
  emailChangeCode: {
    type: String
  },
  emailChangeCodeExpiry: {
    type: Date
  },
  emailChangeAttempts: {
    type: Number,
    default: 0
  },
  isActive: {
    type: Boolean,
    default: true
  },
  // Dinaikkan saat logout, ganti password, atau ubah akun untuk mencabut JWT lama.
  tokenVersion: {
    type: Number,
    default: 0
  },
  createdAt: {
    type: Date,
    default: Date.now
  },
  lastLogin: {
    type: Date
  },
  resetPasswordCode: {
    type: String
  },
  resetPasswordCodeExpiry: {
    type: Date
  },
  resetPasswordAttempts: {
    type: Number,
    default: 0
  },
  // Default true agar akun lama tidak memicu peringatan; di-set false pada akun baru atau pasca ubah oleh Super Admin.
  hasChangedUsername: {
    type: Boolean,
    default: true
  },
  hasChangedPassword: {
    type: Boolean,
    default: true
  },
  hasChangedEmail: {
    type: Boolean,
    default: true
  }
});

module.exports = mongoose.model('User', userSchema);