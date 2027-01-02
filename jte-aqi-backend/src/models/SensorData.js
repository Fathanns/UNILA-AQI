const mongoose = require('mongoose');

const sensorDataSchema = new mongoose.Schema({
  roomId: {
    type: mongoose.Schema.Types.ObjectId,
    ref: 'Room',
    required: true
  },
  roomName: { type: String, required: true },
  buildingName: { type: String, required: true },
  aqi: { type: Number, default: null },
  pm25: { type: Number, default: null },
  pm10: { type: Number, default: null },
  co: { type: Number, default: null },
  so2: { type: Number, default: null },
  o3: { type: Number, default: null },
  no2: { type: Number, default: null },
  temperature: { type: Number, default: null },
  humidity: { type: Number, default: null },
  // Selain 5 kategori ISPU, 'error' dan 'no_data' menandai pembacaan gagal atau kosong.
  category: {
    type: String,
    enum: ['baik', 'sedang', 'tidak_sehat', 'sangat_tidak_sehat', 'berbahaya', 'error', 'no_data'],
    required: true
  },
  
  // Menandai pembacaan tidak wajar agar bisa disaring saat agregasi grafik historis.
  isAnomaly: {
    type: Boolean,
    default: false,
    index: true,
  },
  anomalyType: {
    type: String,
    default: null,
  },

  timestamp: {
    type: Date,
    default: Date.now,
    index: true
  }
});

sensorDataSchema.index({ roomId: 1, timestamp: -1 });
sensorDataSchema.index({ timestamp: -1 });
// Indeks gabungan untuk query rentang waktu per ruangan dengan filter anomali.
sensorDataSchema.index({ roomId: 1, timestamp: 1, isAnomaly: 1 });

module.exports = mongoose.model('SensorData', sensorDataSchema);