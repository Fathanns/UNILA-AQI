const mongoose = require('mongoose');

const roomSchema = new mongoose.Schema({
  name: {
    type: String,
    required: true,
    trim: true
  },
  building: {
    type: mongoose.Schema.Types.ObjectId,
    ref: 'Building',
    required: true
  },
  // Disimpan denormalisasi untuk tampilan cepat dan disinkronkan saat nama gedung berubah.
  buildingName: {
    type: String,
    required: true
  },
  iotDeviceId: {
    type: String,
    default: null
  },
  // Jika false, ruangan disembunyikan dari dashboard, preferensi ruangan, dan notifikasi.
  isVisibleOnDashboard: {
    type: Boolean,
    default: true
  },
  // Bernilai null jika belum ada data valid agar UI menampilkan status "Tidak Ada Data".
  currentAQI: {
    type: Number,
    default: null
  },
  // Tiap parameter bernilai null jika tidak dikirim oleh perangkat IoT.
  currentData: {
    pm25: { type: Number, default: null },
    pm10: { type: Number, default: null },
    co: { type: Number, default: null },
    so2: { type: Number, default: null },
    o3: { type: Number, default: null },
    no2: { type: Number, default: null },
    temperature: { type: Number, default: null },
    humidity: { type: Number, default: null },
    updatedAt: { type: Date }
  },
  demoMode: {
    type: Boolean,
    default: false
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

module.exports = mongoose.model('Room', roomSchema);