const mongoose = require('mongoose');

const buildingSchema = new mongoose.Schema({
  name: {
    type: String,
    required: true,
    trim: true
  },
  code: {
    type: String,
    unique: true,
    sparse: true, // ✅ FIX: izinkan banyak dokumen tanpa `code`
    trim: true,
    uppercase: true
  },
  description: {
    type: String,
    trim: true
  },
  roomCount: {
    type: Number,
    default: 0
  },
  lastEditedAt: {
    type: Date,
    default: null
  },
  lastEditedBy: {
    type: mongoose.Schema.Types.ObjectId,
    ref: 'User',
    default: null
  },
  lastEditedByName: {
    type: String,
    default: null
  },
  lastEditedByAdminId: {
    type: String,
    default: null
  },
  createdAt: {
    type: Date,
    default: Date.now,
    immutable: true
  },
  updatedAt: {
    type: Date,
    default: Date.now
  }
});

// Hook lama dinonaktifkan, biar service yang atur manual
// buildingSchema.pre('save', function(next) {
//   this.updatedAt = Date.now();
//   next();
// });

// buildingSchema.pre('findOneAndUpdate', function(next) {
//   this.set({ updatedAt: Date.now() });
//   next();
// });

module.exports = mongoose.model('Building', buildingSchema);