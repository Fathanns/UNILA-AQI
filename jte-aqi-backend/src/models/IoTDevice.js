const mongoose = require('mongoose');

const iotDeviceSchema = new mongoose.Schema({
  name: {
    type: String,
    required: true,
    trim: true
  },
  description: {
    type: String,
    trim: true
  },
  apiEndpoint: {
    type: String,
    required: true,
    trim: true
  },
  lastUpdate: {
    type: Date
  },
  // Diperbarui otomatis oleh iotService berdasarkan hasil polling apiEndpoint.
  status: {
    type: String,
    enum: ['online', 'offline'],
    default: 'offline'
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
  // Snapshot identitas admin terakhir agar tetap tampil meski akun dihapus.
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
    default: Date.now
  },
  updatedAt: {
    type: Date,
    default: Date.now
  }
});

module.exports = mongoose.model('IoTDevice', iotDeviceSchema);