const mongoose = require('mongoose');

const changeHistorySchema = new mongoose.Schema({
  entityType: {
    type: String,
    enum: ['building', 'room', 'iot_device'],
    required: true,
    index: true,
  },
  entityId: {
    type: mongoose.Schema.Types.ObjectId,
    required: true,
    index: true,
  },
  action: {
    type: String,
    enum: ['create', 'update'],
    default: 'update',
  },
  isInitial: {
    type: Boolean,
    default: false,
  },
  snapshot: {
    type: mongoose.Schema.Types.Mixed,
    required: true,
  },
  editedAt: {
    type: Date,
    default: Date.now,
    index: true,
  },
  editedBy: {
    type: mongoose.Schema.Types.ObjectId,
    ref: 'User',
    default: null,
  },
  // Snapshot identitas admin agar riwayat tetap terbaca meski akun dihapus.
  editedByName: {
    type: String,
    default: null,
  },
  editedByAdminId: {
    type: String,
    default: null,
  },
});

changeHistorySchema.index({ entityType: 1, entityId: 1, editedAt: -1 });
// Pastikan setiap entitas hanya memiliki satu entri riwayat awal (isInitial: true).
changeHistorySchema.index(
  { entityType: 1, entityId: 1, isInitial: 1 },
  {
    unique: true,
    partialFilterExpression: { isInitial: true },
  }
);

module.exports = mongoose.model('ChangeHistory', changeHistorySchema);