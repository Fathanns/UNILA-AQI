const http = require('http');
const url = require('url');

// ============================================================
// KONFIGURASI SIMULATOR STANDALONE — Ruang Seminar Lantai 1
// ============================================================
const DEVICE_ID = 'ruangSeminarLantai1';
const ROOM_NAME = 'Ruang Seminar Lantai 1';
const DEFAULT_PORT = 3003;
const PORT = Number(process.env.PORT || process.env.IOT_PORT || DEFAULT_PORT);
const HOST = '0.0.0.0';

const GENERATE_INTERVAL_MS = 1000; // Generate data setiap 1 detik
const PUSH_INTERVAL_MS = 5000;     // Cek & push ke backend setiap 5 detik
const PUSH_TIMEOUT_MS = 8000;
const FREEZE_PROBABILITY = 0.05;   // 5% peluang data tidak di-generate (freeze) pada siklus 5 detik

const ANOMALY_CHECK_SECONDS = 60;    // Cek anomali setiap 1 menit
const ANOMALY_DURATION_SECONDS = 60; // Durasi anomali aktif 1 menit
const ANOMALY_COOLDOWN_SECONDS = 60; // Cooldown setelah anomali selesai 1 menit

const INGEST_URL = process.env.INGEST_URL || '';
const INGEST_SECRET = process.env.INGEST_SECRET || '';

const DAY_NAMES = ['Minggu', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu'];
const SENSOR_KEYS = ['pm25', 'pm10', 'co', 'so2', 'o3', 'no2', 'temperature', 'humidity'];

// ============================================================
// DATA RENTANG HARIAN (WIB) — 7 Hari x 48 Slot (30 Menit)
// Setiap array berisi 49 titik batas; slot i (0..47) = [pts[i], pts[i + 1]]
// ============================================================
const WEEKLY_BREAKPOINTS = {
  0: { // Minggu
    pm25: [10.72, 10.46, 11.14, 12.38, 12.29, 12.64, 13.08, 12.54, 7.98, 6.49, 5.16, 4.41, 5.89, 6.89, 7.29, 14.77, 16.89, 17.93, 18.08, 15.37, 20.11, 18.58, 18.39, 21.39, 23.15, 18.55, 17.49, 18.26, 18.30, 18.12, 19.04, 16.97, 15.55, 15.81, 17.87, 20.06, 14.85, 12.28, 11.61, 13.62, 19.55, 22.33, 23.25, 29.67, 31.48, 33.44, 32.57, 27.51, 23.04],
    pm10: [14.83, 15.22, 17.37, 17.32, 17.92, 17.47, 17.47, 18.10, 14.00, 10.09, 7.78, 6.62, 9.27, 10.23, 11.21, 19.47, 23.92, 25.76, 27.66, 22.89, 28.08, 26.37, 27.61, 31.13, 33.46, 27.72, 25.65, 27.84, 27.96, 28.79, 28.31, 25.34, 24.99, 23.02, 26.46, 29.86, 22.46, 18.27, 20.39, 21.41, 29.27, 34.44, 35.09, 48.41, 54.99, 54.69, 58.47, 46.72, 33.35],
    co: [263.58, 261.82, 256.96, 259.36, 260.45, 265.89, 260.00, 260.73, 271.30, 269.26, 263.33, 262.55, 302.69, 310.22, 299.86, 300.66, 310.15, 297.33, 307.04, 301.04, 317.05, 296.90, 293.59, 299.94, 287.31, 290.84, 280.68, 280.62, 282.72, 280.90, 285.86, 295.00, 304.01, 308.59, 313.91, 252.31, 257.56, 266.66, 286.91, 249.72, 249.01, 267.79, 262.00, 258.18, 251.86, 245.49, 240.92, 230.79, 258.36],
    so2: [15.31, 15.17, 15.04, 14.61, 14.98, 14.76, 15.17, 14.89, 15.16, 15.54, 14.60, 14.62, 15.92, 16.54, 16.62, 15.79, 16.36, 16.72, 16.77, 16.19, 16.34, 16.08, 16.03, 15.86, 16.34, 16.93, 16.69, 16.12, 16.05, 16.36, 15.80, 14.78, 15.06, 15.10, 15.58, 15.25, 16.09, 16.64, 16.14, 16.56, 17.01, 16.75, 16.94, 16.40, 15.89, 14.76, 15.78, 15.64, 14.60],
    no2: [14.25, 15.05, 15.22, 14.94, 14.81, 14.80, 15.10, 14.36, 13.85, 13.92, 14.23, 14.58, 15.57, 16.34, 17.21, 16.72, 17.59, 16.86, 17.19, 16.97, 16.80, 16.70, 16.07, 15.80, 15.61, 15.18, 16.18, 15.92, 16.08, 16.88, 17.01, 16.65, 17.33, 16.92, 17.18, 17.58, 17.51, 18.14, 18.02, 16.96, 17.30, 17.31, 17.32, 16.16, 16.41, 16.52, 16.66, 17.41, 15.36],
    o3: [6.48, 6.68, 6.78, 6.49, 6.43, 6.81, 6.68, 6.76, 6.78, 6.51, 6.59, 7.02, 7.38, 7.51, 7.16, 7.29, 7.46, 7.25, 7.48, 7.51, 7.51, 7.12, 7.10, 7.06, 6.77, 7.24, 7.21, 7.11, 7.23, 7.25, 7.10, 7.30, 7.12, 7.34, 7.52, 7.85, 8.23, 8.07, 8.27, 8.23, 8.22, 7.99, 8.50, 7.43, 7.61, 7.42, 7.26, 7.52, 7.42],
  },
  1: { // Senin
    pm25: [23.04, 18.96, 17.33, 20.87, 15.76, 15.99, 15.77, 16.54, 16.08, 14.66, 15.14, 14.93, 17.70, 19.58, 19.68, 20.54, 25.69, 27.47, 28.66, 27.11, 29.12, 24.42, 23.95, 24.20, 25.08, 26.19, 27.16, 27.02, 24.23, 23.06, 22.62, 22.39, 22.99, 23.06, 26.91, 29.49, 29.17, 22.07, 15.32, 12.07, 10.96, 16.50, 14.29, 11.48, 10.41, 8.95, 8.56, 10.60, 10.65],
    pm10: [33.35, 26.92, 24.24, 29.67, 23.67, 23.90, 22.19, 21.40, 22.37, 21.30, 22.46, 20.57, 25.94, 29.84, 29.90, 30.16, 37.57, 41.64, 42.85, 39.88, 41.98, 36.62, 36.29, 36.30, 37.10, 38.75, 40.19, 36.67, 35.88, 35.48, 35.43, 35.98, 36.13, 36.10, 40.70, 40.70, 40.32, 31.64, 21.70, 18.17, 16.82, 24.30, 21.33, 16.99, 15.01, 13.85, 12.96, 15.19, 15.81],
    co: [258.36, 260.39, 256.55, 237.49, 236.89, 226.64, 221.03, 213.74, 214.01, 335.49, 259.30, 240.72, 241.49, 292.02, 294.22, 303.29, 309.54, 392.11, 358.64, 338.29, 316.01, 418.23, 320.83, 260.71, 236.20, 337.05, 285.23, 242.03, 231.42, 264.04, 246.08, 226.98, 216.82, 289.43, 284.57, 282.47, 275.45, 394.18, 458.82, 371.44, 327.60, 306.03, 287.04, 340.40, 296.03, 307.45, 306.30, 265.85, 220.84],
    so2: [14.60, 15.05, 14.95, 14.54, 14.84, 14.63, 14.71, 14.72, 14.04, 14.78, 15.03, 14.81, 15.80, 16.10, 16.67, 16.78, 16.86, 16.06, 15.63, 15.67, 16.55, 15.84, 16.42, 15.59, 15.56, 15.83, 16.01, 15.62, 15.14, 15.26, 15.77, 16.06, 16.00, 16.56, 15.55, 16.80, 15.64, 14.77, 15.30, 15.45, 15.40, 15.07, 15.54, 14.37, 14.44, 13.72, 13.84, 13.77, 13.14],
    no2: [15.36, 14.58, 14.18, 14.80, 14.88, 14.88, 15.05, 15.01, 14.78, 15.03, 14.61, 14.74, 16.17, 16.13, 16.51, 15.97, 16.84, 16.33, 16.52, 16.44, 16.39, 15.88, 15.96, 16.30, 15.87, 15.77, 16.03, 15.90, 15.72, 15.99, 16.49, 15.81, 16.57, 16.35, 16.01, 16.54, 16.48, 17.78, 18.96, 19.12, 19.02, 19.13, 19.79, 19.06, 18.65, 18.05, 17.50, 17.48, 17.69],
    o3: [7.42, 7.26, 6.99, 7.35, 7.35, 7.34, 7.19, 7.05, 7.32, 7.02, 7.29, 7.31, 7.89, 7.80, 7.63, 8.05, 7.94, 8.29, 8.01, 8.07, 7.96, 7.75, 7.80, 7.62, 7.76, 7.97, 7.85, 7.85, 7.78, 7.80, 7.98, 7.83, 7.80, 7.66, 8.14, 8.18, 8.04, 9.61, 10.29, 10.27, 10.05, 10.01, 10.44, 10.23, 9.59, 10.01, 9.33, 9.59, 9.27],
  },
  2: { // Selasa
    pm25: [10.65, 10.49, 10.16, 10.22, 10.06, 9.68, 9.61, 9.36, 8.92, 8.54, 8.99, 12.53, 18.05, 19.44, 20.74, 22.72, 22.39, 22.58, 21.96, 21.82, 18.77, 17.15, 16.18, 15.69, 16.17, 15.13, 14.49, 14.78, 14.95, 14.61, 14.53, 11.29, 9.79, 9.39, 10.25, 12.71, 13.55, 17.81, 19.90, 20.62, 20.55, 17.81, 16.45, 15.02, 14.51, 14.29, 13.84, 14.45, 13.52],
    pm10: [15.81, 15.22, 14.82, 15.46, 14.77, 13.95, 14.49, 14.83, 15.04, 14.76, 13.63, 17.64, 24.86, 27.63, 28.93, 31.26, 31.77, 32.78, 33.79, 32.05, 27.01, 25.57, 24.35, 24.17, 24.02, 22.94, 22.29, 21.48, 21.28, 20.70, 21.23, 16.70, 14.18, 12.90, 14.75, 19.02, 21.05, 27.47, 29.71, 31.61, 31.28, 26.96, 24.92, 21.89, 20.24, 20.08, 19.13, 20.30, 19.48],
    co: [220.84, 312.17, 365.11, 391.73, 396.15, 388.18, 384.84, 414.07, 426.26, 422.84, 436.98, 418.29, 488.57, 454.41, 450.84, 313.68, 321.07, 310.21, 326.41, 278.85, 295.16, 289.01, 297.77, 236.30, 260.86, 265.78, 263.26, 233.42, 223.33, 266.79, 293.13, 309.77, 316.39, 274.04, 244.26, 299.29, 330.24, 341.89, 344.13, 348.44, 335.97, 334.64, 336.07, 422.18, 516.38, 455.14, 411.15, 388.64, 368.34],
    so2: [13.14, 13.85, 13.29, 13.03, 13.67, 13.61, 13.64, 14.13, 14.02, 13.84, 13.39, 13.02, 14.70, 14.91, 14.66, 14.73, 15.34, 14.65, 15.26, 14.84, 14.86, 14.13, 14.45, 13.73, 14.20, 14.15, 13.87, 14.40, 14.61, 14.36, 14.24, 14.32, 14.13, 14.03, 15.03, 14.64, 14.71, 14.24, 14.52, 14.59, 14.89, 14.81, 15.35, 14.73, 14.58, 13.74, 13.49, 13.24, 13.20],
    no2: [17.69, 17.19, 17.21, 16.41, 17.27, 18.57, 17.97, 18.24, 17.54, 17.85, 17.41, 17.48, 18.16, 18.91, 18.89, 19.46, 19.19, 19.50, 19.54, 19.14, 19.43, 19.06, 18.79, 18.69, 17.57, 17.60, 18.71, 18.63, 18.40, 18.58, 18.22, 17.67, 17.96, 18.15, 18.81, 19.55, 18.45, 19.01, 19.20, 19.19, 19.08, 18.87, 19.54, 19.22, 18.67, 18.33, 17.77, 18.13, 18.08],
    o3: [9.27, 9.68, 9.89, 9.69, 9.95, 10.11, 9.69, 9.68, 9.76, 9.62, 9.28, 10.07, 10.16, 10.21, 10.56, 10.09, 10.28, 10.46, 10.83, 10.69, 10.67, 9.83, 10.18, 10.25, 9.99, 10.12, 10.25, 10.33, 10.29, 9.90, 10.38, 10.42, 10.36, 9.99, 10.43, 10.14, 10.56, 10.47, 10.52, 10.12, 10.99, 10.68, 10.59, 10.21, 9.97, 9.90, 10.34, 10.11, 8.92],
  },
  3: { // Rabu
    pm25: [13.52, 12.66, 9.82, 6.62, 5.48, 7.08, 7.75, 8.64, 8.82, 8.82, 8.46, 8.54, 11.25, 9.91, 9.35, 9.02, 8.91, 8.91, 6.57, 4.85, 4.04, 4.82, 5.14, 4.29, 3.73, 3.82, 3.86, 3.77, 3.88, 3.76, 3.74, 3.63, 3.51, 3.56, 4.36, 4.50, 4.58, 9.72, 12.28, 13.60, 13.54, 13.89, 13.47, 11.41, 14.73, 16.03, 16.70, 15.03, 12.17],
    pm10: [19.48, 19.30, 15.09, 10.08, 7.92, 10.63, 11.94, 12.51, 12.67, 12.72, 12.82, 13.23, 16.36, 14.15, 13.20, 12.61, 12.41, 12.34, 9.35, 7.14, 6.31, 7.36, 7.99, 6.10, 5.28, 4.94, 4.78, 4.68, 4.93, 4.87, 4.76, 4.68, 4.80, 4.83, 5.61, 5.78, 5.86, 14.62, 18.34, 18.93, 19.94, 20.84, 20.23, 17.34, 22.52, 24.43, 25.07, 22.86, 18.17],
    co: [368.34, 444.86, 468.21, 450.23, 378.15, 341.28, 334.70, 401.49, 409.55, 451.87, 396.36, 371.16, 388.56, 344.54, 311.53, 382.67, 409.34, 358.09, 322.57, 314.67, 301.67, 295.05, 349.02, 304.54, 292.09, 284.52, 274.05, 249.65, 210.12, 229.60, 243.97, 243.74, 252.12, 260.54, 267.65, 269.15, 280.50, 277.46, 303.69, 387.39, 301.83, 267.95, 286.21, 286.73, 278.35, 292.79, 227.38, 211.18, 270.48],
    so2: [13.20, 13.55, 13.41, 13.38, 14.00, 13.46, 14.19, 13.64, 13.62, 13.26, 13.49, 13.67, 14.22, 14.37, 14.85, 14.79, 14.04, 14.59, 14.89, 14.47, 14.19, 14.73, 14.26, 14.31, 14.58, 13.93, 13.98, 14.12, 13.81, 14.56, 13.55, 13.36, 13.97, 14.31, 14.43, 14.68, 14.37, 14.22, 13.97, 14.55, 14.56, 14.27, 15.05, 14.89, 14.36, 14.25, 13.79, 13.97, 13.57],
    no2: [18.08, 18.07, 17.30, 17.92, 18.48, 18.05, 18.46, 17.92, 17.28, 17.34, 17.62, 17.53, 19.30, 19.59, 18.98, 19.98, 19.23, 19.67, 19.51, 19.20, 19.27, 18.49, 18.61, 18.37, 18.96, 18.54, 18.53, 18.48, 19.14, 19.31, 17.86, 18.31, 17.87, 18.21, 18.75, 18.83, 20.08, 19.66, 19.63, 20.57, 19.91, 19.89, 20.09, 18.47, 18.64, 18.55, 18.36, 18.33, 17.71],
    o3: [8.92, 9.13, 9.31, 9.49, 9.46, 9.80, 9.69, 9.39, 9.05, 9.03, 9.70, 9.52, 10.25, 10.48, 10.56, 10.25, 10.24, 10.63, 10.22, 10.79, 10.62, 10.71, 9.60, 9.77, 9.99, 9.61, 9.91, 10.35, 9.85, 9.71, 9.70, 9.73, 9.83, 9.67, 9.95, 9.66, 9.60, 10.05, 9.76, 9.60, 9.26, 9.52, 9.41, 9.23, 9.10, 8.61, 8.80, 9.08, 9.05],
  },
  4: { // Kamis
    pm25: [12.17, 13.39, 14.38, 14.36, 14.25, 14.31, 14.31, 15.08, 14.89, 15.24, 14.87, 14.53, 19.05, 15.12, 10.69, 6.19, 4.21, 3.46, 5.50, 6.17, 6.50, 5.41, 5.04, 6.58, 6.95, 7.03, 7.42, 6.95, 6.96, 7.49, 7.42, 7.43, 7.60, 7.38, 6.45, 6.05, 6.01, 6.75, 7.47, 7.65, 5.81, 4.62, 4.21, 3.74, 3.44, 4.97, 5.55, 5.56, 5.42],
    pm10: [18.17, 19.38, 19.10, 19.40, 21.04, 21.30, 21.11, 20.98, 21.95, 21.84, 21.08, 22.02, 29.41, 23.55, 16.61, 9.37, 6.36, 5.04, 7.74, 8.43, 9.27, 7.74, 6.93, 9.67, 10.52, 10.50, 10.35, 10.03, 10.40, 10.54, 10.80, 10.43, 10.94, 11.47, 9.79, 8.99, 8.58, 9.82, 10.26, 10.78, 8.41, 6.20, 5.38, 5.24, 5.01, 6.57, 7.49, 8.62, 7.56],
    co: [270.48, 274.64, 273.74, 278.29, 236.51, 209.96, 239.02, 250.84, 258.20, 412.72, 297.54, 231.23, 209.39, 250.48, 263.69, 349.84, 266.18, 304.30, 329.55, 288.70, 271.65, 245.04, 221.97, 224.25, 213.31, 217.45, 214.49, 261.83, 297.04, 319.72, 267.06, 247.64, 229.94, 281.97, 404.45, 413.98, 442.34, 405.31, 419.36, 379.35, 346.76, 284.98, 247.74, 253.61, 256.92, 261.72, 266.44, 220.22, 271.31],
    so2: [13.57, 13.43, 13.52, 13.30, 13.07, 13.24, 13.45, 13.38, 13.04, 13.19, 13.22, 13.59, 14.02, 14.20, 14.14, 14.63, 14.70, 15.21, 15.32, 15.05, 14.79, 14.03, 14.26, 14.66, 14.35, 15.12, 14.19, 14.04, 14.07, 14.14, 14.14, 14.41, 14.55, 14.76, 14.78, 14.42, 15.22, 14.95, 15.31, 14.79, 14.92, 15.20, 14.99, 14.46, 13.46, 14.07, 13.74, 13.58, 13.16],
    no2: [17.71, 17.01, 17.04, 17.30, 17.73, 17.11, 17.58, 18.08, 17.69, 17.53, 18.04, 18.23, 18.70, 19.19, 19.62, 20.03, 20.14, 19.20, 19.31, 19.35, 19.09, 18.35, 18.63, 18.47, 18.91, 18.36, 18.62, 18.39, 18.12, 18.12, 19.24, 17.89, 18.41, 19.06, 20.30, 20.07, 19.52, 19.68, 19.58, 20.39, 20.25, 19.36, 19.49, 19.70, 19.86, 19.40, 19.46, 19.62, 19.08],
    o3: [9.05, 8.72, 8.54, 9.25, 8.95, 8.83, 8.50, 8.99, 9.31, 9.26, 9.53, 9.61, 10.35, 10.10, 10.45, 10.41, 10.42, 10.02, 10.43, 10.46, 10.48, 10.25, 9.79, 10.03, 9.88, 10.33, 10.11, 9.66, 9.74, 9.48, 10.06, 9.76, 9.53, 9.66, 10.28, 10.15, 10.61, 10.37, 10.75, 10.59, 10.49, 10.35, 10.39, 10.01, 10.32, 9.60, 9.59, 9.81, 9.79],
  },
  5: { // Jumat
    pm25: [5.42, 4.36, 4.05, 2.90, 2.44, 3.17, 3.67, 3.97, 3.80, 3.59, 8.02, 9.75, 13.14, 15.44, 15.73, 10.89, 9.06, 11.15, 11.97, 9.47, 8.33, 6.55, 5.07, 4.62, 4.45, 3.69, 3.92, 3.99, 4.04, 3.81, 3.74, 4.43, 4.60, 4.93, 5.68, 5.72, 8.97, 10.19, 10.21, 9.20, 8.66, 8.43, 11.07, 10.47, 10.55, 9.37, 6.85, 5.68, 4.66],
    pm10: [7.56, 6.55, 5.97, 4.31, 3.55, 4.39, 4.81, 5.01, 4.87, 4.74, 11.70, 14.53, 20.29, 22.88, 24.01, 18.04, 14.63, 16.99, 17.52, 12.58, 10.90, 8.51, 7.29, 6.62, 6.43, 4.83, 5.58, 5.79, 5.87, 5.01, 4.79, 6.21, 6.80, 7.14, 8.18, 7.74, 12.54, 14.00, 15.56, 13.09, 11.74, 11.59, 16.79, 15.59, 14.57, 14.41, 10.33, 8.98, 6.71],
    co: [271.31, 270.03, 270.02, 264.88, 268.18, 264.04, 266.85, 242.96, 242.17, 231.18, 247.27, 394.69, 418.92, 359.62, 328.60, 309.75, 314.46, 404.10, 417.73, 378.85, 337.20, 454.11, 382.11, 350.99, 326.80, 345.75, 293.64, 283.69, 277.64, 286.58, 280.91, 264.86, 257.71, 256.67, 262.19, 327.90, 320.94, 291.43, 295.76, 366.92, 340.08, 329.98, 314.61, 309.85, 302.03, 311.19, 298.29, 296.68, 281.19],
    so2: [13.16, 13.57, 13.50, 13.05, 13.78, 13.06, 13.12, 13.29, 13.68, 12.71, 13.89, 13.95, 14.90, 15.00, 14.93, 14.76, 14.48, 14.89, 14.82, 15.39, 15.09, 14.94, 15.26, 14.89, 14.79, 14.43, 14.17, 14.79, 14.51, 14.83, 13.67, 14.62, 14.40, 14.26, 14.36, 14.78, 14.74, 15.14, 15.35, 14.49, 14.67, 15.01, 14.86, 13.95, 14.40, 14.48, 14.28, 13.64, 13.67],
    no2: [19.08, 18.68, 19.53, 18.60, 18.75, 19.81, 19.32, 18.41, 18.63, 18.38, 18.65, 17.82, 18.39, 18.61, 20.03, 20.42, 20.17, 20.33, 20.21, 19.98, 19.50, 20.37, 20.00, 19.83, 20.13, 19.96, 20.72, 19.94, 20.27, 19.57, 19.81, 20.01, 20.00, 19.75, 19.93, 20.31, 19.69, 19.84, 19.78, 20.43, 19.32, 20.14, 19.41, 18.34, 17.97, 18.01, 18.16, 18.65, 17.86],
    o3: [9.79, 9.64, 9.49, 9.32, 9.62, 9.22, 9.44, 9.36, 9.80, 9.79, 9.63, 9.46, 10.00, 10.07, 10.22, 10.00, 10.50, 10.29, 10.13, 10.30, 9.96, 10.13, 10.15, 9.87, 10.00, 9.90, 9.96, 9.90, 9.86, 10.04, 10.23, 10.24, 10.45, 10.09, 10.50, 10.63, 10.35, 10.35, 10.26, 10.55, 10.12, 10.50, 10.40, 9.99, 9.89, 9.54, 9.71, 9.94, 9.65],
  },
  6: { // Sabtu
    pm25: [4.66, 4.75, 4.57, 5.77, 5.52, 5.59, 5.75, 6.14, 6.17, 5.99, 6.15, 5.68, 5.10, 3.90, 3.08, 2.65, 2.55, 2.52, 2.53, 2.48, 2.49, 2.32, 3.61, 3.92, 4.01, 3.39, 6.97, 8.20, 8.91, 9.07, 8.94, 8.08, 7.53, 7.17, 6.09, 4.62, 4.23, 6.16, 7.17, 7.51, 7.98, 8.09, 8.30, 6.28, 5.11, 4.82, 4.72, 3.24, 2.14],
    pm10: [6.71, 6.75, 6.87, 7.59, 8.07, 8.73, 8.52, 8.61, 8.70, 8.58, 8.27, 7.99, 7.46, 5.26, 4.43, 4.17, 4.08, 3.97, 3.98, 3.88, 3.90, 3.40, 5.06, 5.80, 5.88, 5.01, 9.80, 11.78, 12.98, 13.48, 13.68, 11.65, 10.28, 10.70, 8.85, 6.34, 5.38, 8.18, 9.59, 9.83, 11.52, 12.35, 12.77, 8.70, 7.37, 6.63, 4.77, 4.12, 2.97],
    co: [281.19, 421.70, 377.67, 361.02, 338.10, 355.66, 340.55, 403.31, 371.37, 360.05, 347.82, 350.66, 328.53, 320.83, 308.86, 302.07, 282.37, 395.66, 308.13, 272.75, 256.34, 317.21, 287.83, 279.97, 272.37, 341.85, 280.61, 254.45, 227.69, 233.11, 224.73, 304.63, 330.11, 342.96, 284.65, 274.35, 248.74, 313.63, 330.54, 172.45, 93.87, 53.94, 34.29, 22.12, 16.10, 13.62, 9.97, 7.74, 272.02],
    so2: [13.67, 13.30, 13.87, 13.29, 12.95, 12.83, 13.25, 13.01, 14.09, 14.17, 13.73, 13.87, 14.40, 15.38, 15.55, 14.25, 14.86, 15.58, 15.11, 15.46, 15.09, 14.22, 14.14, 14.27, 14.39, 14.15, 14.06, 13.76, 13.51, 13.88, 13.70, 14.12, 14.08, 13.80, 13.95, 14.54, 14.48, 14.45, 15.08, 15.07, 14.47, 14.43, 14.54, 13.42, 13.76, 14.08, 13.84, 13.85, 13.78],
    no2: [17.86, 17.49, 17.89, 18.10, 17.35, 17.28, 18.10, 17.77, 17.52, 17.49, 17.65, 17.24, 18.40, 17.64, 17.40, 18.08, 17.58, 18.58, 18.65, 19.03, 18.50, 17.73, 17.35, 17.50, 16.87, 16.77, 16.69, 16.91, 16.26, 17.53, 17.31, 17.39, 16.48, 17.22, 17.07, 17.64, 17.60, 17.99, 17.23, 17.37, 18.18, 17.79, 17.94, 17.26, 16.31, 15.86, 16.46, 17.33, 15.43],
    o3: [9.65, 9.46, 9.58, 9.63, 9.46, 9.58, 8.91, 9.03, 8.50, 9.14, 8.81, 8.56, 9.46, 9.57, 9.23, 9.76, 9.85, 10.15, 10.22, 9.91, 10.12, 9.50, 9.12, 9.25, 9.47, 9.44, 9.75, 9.15, 8.81, 9.13, 8.84, 9.13, 9.36, 9.62, 9.40, 9.87, 9.80, 9.97, 10.15, 9.90, 9.57, 9.55, 9.34, 9.00, 9.29, 9.56, 10.16, 9.96, 9.19],
  },
};

// ============================================================
// UTILITAS WAKTU WIB (UTC+7) & RANDOM
// ============================================================
function getWIBTimeInfo(date = new Date()) {
  const wib = new Date(date.getTime() + 7 * 60 * 60 * 1000);
  const dayIndex = wib.getUTCDay(); // 0 = Minggu .. 6 = Sabtu
  const hours = wib.getUTCHours();
  const minutes = wib.getUTCMinutes();
  const seconds = wib.getUTCSeconds();
  const slotIndex = hours * 2 + (minutes >= 30 ? 1 : 0); // 0..47
  const slotStartMin = minutes >= 30 ? '30' : '00';
  const slotEndMin = minutes >= 30 ? '59' : '29';
  const hh = String(hours).padStart(2, '0');
  const mm = String(minutes).padStart(2, '0');
  const ss = String(seconds).padStart(2, '0');

  return {
    dayIndex,
    dayName: DAY_NAMES[dayIndex],
    hours,
    minutes,
    seconds,
    slotIndex,
    slotLabel: `${hh}:${slotStartMin} - ${hh}:${slotEndMin}`,
    timeLabel: `${hh}:${mm}:${ss} WIB`,
  };
}

function randFloat(a, b, decimals = 2) {
  const low = Math.min(a, b);
  const high = Math.max(a, b);
  const val = low + Math.random() * (high - low);
  return Number(val.toFixed(decimals));
}

function randInt(a, b) {
  const low = Math.ceil(Math.min(a, b));
  const high = Math.floor(Math.max(a, b));
  return Math.floor(low + Math.random() * (high - low + 1));
}

function getSlotValue(dayIndex, param, slotIndex) {
  const series = WEEKLY_BREAKPOINTS[dayIndex][param];
  return randFloat(series[slotIndex], series[slotIndex + 1], 2);
}

// ============================================================
// STATE SIMULATOR (INDEPENDEN PER RUANGAN)
// ============================================================
const state = {
  currentData: null,
  lastPushedData: null,
  isFrozen: false,
  pushCount: 0,
  skipCount: 0,
  freezeCount: 0,
  lastGeneratedAt: null,
  anomaly: {
    mode: 'normal', // 'normal' | 'active' | 'cooldown'
    type: null,     // 'berbahaya' | 'sangat_tidak_sehat' | 'tidak_sehat' | 'sedang'
    tempLock: null, // 'panas' | 'dingin' | 'hangat_nyaman' | 'sejuk_nyaman'
    humLock: null,  // 'lembab' | 'kurang_lembab' | 'normal'
    remainingSec: 0,
    ticksSinceCheck: 0,
  },
};

// ============================================================
// ANOMALY STATE MACHINE (1 menit cek, 1 menit aktif, 1 menit cooldown)
// ============================================================
function rollAnomaly() {
  const r = Math.random();
  if (r < 0.01) {
    return {
      type: 'berbahaya',
      tempLock: Math.random() < 0.5 ? 'panas' : 'dingin',
      humLock: Math.random() < 0.5 ? 'lembab' : 'kurang_lembab',
    };
  }
  if (r < 0.02) {
    return {
      type: 'sangat_tidak_sehat',
      tempLock: Math.random() < 0.5 ? 'panas' : 'dingin',
      humLock: Math.random() < 0.5 ? 'lembab' : 'kurang_lembab',
    };
  }
  if (r < 0.03) {
    return {
      type: 'tidak_sehat',
      tempLock: Math.random() < 0.5 ? 'hangat_nyaman' : 'sejuk_nyaman',
      humLock: 'normal',
    };
  }
  if (r < 0.04) {
    return {
      type: 'sedang',
      tempLock: Math.random() < 0.5 ? 'hangat_nyaman' : 'sejuk_nyaman',
      humLock: 'normal',
    };
  }
  return null;
}

function advanceAnomalyClock() {
  const a = state.anomaly;

  if (a.mode === 'active') {
    a.remainingSec -= 1;
    if (a.remainingSec <= 0) {
      console.log(`🧊 [${DEVICE_ID}] Anomali "${a.type}" selesai → masuk cooldown ${ANOMALY_COOLDOWN_SECONDS} detik`);
      a.mode = 'cooldown';
      a.type = null;
      a.tempLock = null;
      a.humLock = null;
      a.remainingSec = ANOMALY_COOLDOWN_SECONDS;
    }
    return;
  }

  if (a.mode === 'cooldown') {
    a.remainingSec -= 1;
    if (a.remainingSec <= 0) {
      console.log(`✅ [${DEVICE_ID}] Cooldown anomali selesai → kembali ke mode normal`);
      a.mode = 'normal';
      a.remainingSec = 0;
      a.ticksSinceCheck = 0;
    }
    return;
  }

  // Mode normal: cek anomali setiap 60 detik
  a.ticksSinceCheck += 1;
  if (a.ticksSinceCheck >= ANOMALY_CHECK_SECONDS) {
    a.ticksSinceCheck = 0;
    const triggered = rollAnomaly();
    if (triggered) {
      a.mode = 'active';
      a.type = triggered.type;
      a.tempLock = triggered.tempLock;
      a.humLock = triggered.humLock;
      a.remainingSec = ANOMALY_DURATION_SECONDS;
      console.log(
        `🚨 [${DEVICE_ID}] ANOMALI AKTIF: ${a.type} (suhu=${a.tempLock}, kelembaban=${a.humLock}) selama ${ANOMALY_DURATION_SECONDS} detik`
      );
    }
  }
}

// ============================================================
// GENERATOR DATA SENSOR (TANPA FIELD AQI)
// ============================================================
function generateTemperature(tempLock) {
  switch (tempLock) {
    case 'panas':
      return randFloat(27.2, 30.0, 1);
    case 'dingin':
      return randFloat(17.0, 20.4, 1);
    case 'hangat_nyaman':
      return randFloat(25.8, 27.1, 1);
    case 'sejuk_nyaman':
      return randFloat(20.5, 22.7, 1);
    default:
      return randFloat(22.8, 25.7, 1);
  }
}

function generateHumidity(humLock) {
  switch (humLock) {
    case 'lembab':
      return randInt(61, 80);
    case 'kurang_lembab':
      return randInt(20, 39);
    default:
      return randInt(40, 60);
  }
}

function generateSensorReading() {
  const now = new Date();
  const wib = getWIBTimeInfo(now);
  const a = state.anomaly;
  const isAnomaly = a.mode === 'active';

  let pm25 = getSlotValue(wib.dayIndex, 'pm25', wib.slotIndex);
  let pm10 = getSlotValue(wib.dayIndex, 'pm10', wib.slotIndex);
  const co = getSlotValue(wib.dayIndex, 'co', wib.slotIndex);
  const so2 = getSlotValue(wib.dayIndex, 'so2', wib.slotIndex);
  const no2 = getSlotValue(wib.dayIndex, 'no2', wib.slotIndex);
  const o3 = getSlotValue(wib.dayIndex, 'o3', wib.slotIndex);
  let temperature = generateTemperature(null);
  let humidity = generateHumidity('normal');

  if (isAnomaly) {
    if (a.type === 'berbahaya') {
      pm25 = randFloat(250.5, 400, 2);
      pm10 = randFloat(421, 470, 2);
    } else if (a.type === 'sangat_tidak_sehat') {
      pm25 = randFloat(150.5, 250.4, 2);
      pm10 = randFloat(351, 420, 2);
    } else if (a.type === 'tidak_sehat') {
      pm25 = randFloat(55.5, 150.4, 2);
      pm10 = randFloat(151, 350, 2);
    } else if (a.type === 'sedang') {
      pm25 = randFloat(15.6, 55.4, 2);
      pm10 = randFloat(51, 150, 2);
    }
    temperature = generateTemperature(a.tempLock);
    humidity = generateHumidity(a.humLock);
  }

  return {
    pm25,
    pm10,
    co,
    so2,
    o3,
    no2,
    temperature,
    humidity,
    isAnomaly,
    anomalyType: isAnomaly ? a.type : null,
    timestamp: now.toISOString(),
    wibDay: wib.dayName,
    wibSlot: wib.slotLabel,
  };
}

function tickGenerate() {
  advanceAnomalyClock();
  if (state.isFrozen && state.currentData) {
    return;
  }
  state.currentData = generateSensorReading();
  state.lastGeneratedAt = state.currentData.timestamp;
}

// ============================================================
// FILTER PARAMETER OPSIONAL (?fields=... / ?exclude=...)
// Memungkinkan pengujian data null pada parameter tertentu
// ============================================================
function filterSensorData(data, fieldsParam, excludeParam) {
  const result = { ...data };

  if (fieldsParam !== undefined) {
    const allowed = new Set(
      String(fieldsParam)
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .filter(Boolean)
    );
    for (const key of SENSOR_KEYS) {
      if (!allowed.has(key)) {
        result[key] = null;
      }
    }
  }

  if (excludeParam !== undefined) {
    const excluded = new Set(
      String(excludeParam)
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .filter(Boolean)
    );
    for (const key of SENSOR_KEYS) {
      if (excluded.has(key)) {
        result[key] = null;
      }
    }
  }

  return result;
}

// ============================================================
// CHANGE DETECTION (EXACT EQUALITY) & PUSH KE BACKEND (5 DETIK)
// ============================================================
function hasDataChanged(current, last) {
  if (!last) return true;
  for (const key of SENSOR_KEYS) {
    if (current[key] !== last[key]) {
      return true;
    }
  }
  return false;
}

function getPublicBase() {
  const base =
    process.env.PUBLIC_BASE_URL ||
    process.env.RENDER_EXTERNAL_URL ||
    `http://localhost:${PORT}`;
  return base.replace(/\/+$/, '');
}

function buildPushPayload(data) {
  return {
    deviceId: DEVICE_ID,
    endpoint: `${getPublicBase()}/data/${DEVICE_ID}`,
    sentAt: new Date().toISOString(),
    data: {
      pm25: data.pm25,
      pm10: data.pm10,
      co: data.co,
      so2: data.so2,
      o3: data.o3,
      no2: data.no2,
      temperature: data.temperature,
      humidity: data.humidity,
      isAnomaly: data.isAnomaly,
      anomalyType: data.anomalyType,
      timestamp: data.timestamp,
    },
  };
}

async function runPushCycle() {
  if (!state.currentData) {
    state.currentData = generateSensorReading();
    state.lastGeneratedAt = state.currentData.timestamp;
  }

  const snapshot = { ...state.currentData };
  const changed = hasDataChanged(snapshot, state.lastPushedData);

  if (!changed) {
    state.skipCount += 1;
    console.log(
      `⏭️  [${DEVICE_ID}] SKIP PUSH: Data sama persis (frozen=${state.isFrozen}, PM2.5=${snapshot.pm25}, PM10=${snapshot.pm10})`
    );
  } else if (INGEST_URL && INGEST_SECRET) {
    const payload = buildPushPayload(snapshot);
    const started = Date.now();
    try {
      const res = await fetch(INGEST_URL, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-Ingest-Secret': INGEST_SECRET,
        },
        body: JSON.stringify(payload),
        signal: AbortSignal.timeout(PUSH_TIMEOUT_MS),
      });

      const body = await res.json().catch(() => ({}));
      const elapsed = Date.now() - started;

      if (res.ok && body.success) {
        state.lastPushedData = snapshot;
        state.pushCount += 1;
        console.log(
          `📤 [${DEVICE_ID}] PUSH → HTTP ${res.status} (${elapsed} ms) PM2.5=${snapshot.pm25} PM10=${snapshot.pm10} Suhu=${snapshot.temperature}°C RH=${snapshot.humidity}%${snapshot.isAnomaly ? ` [ANOMALI: ${snapshot.anomalyType}]` : ''}`
        );
      } else {
        console.log(
          `❌ [${DEVICE_ID}] PUSH gagal → HTTP ${res.status}: ${body.message || 'unknown error'}`
        );
      }
    } catch (err) {
      console.log(`❌ [${DEVICE_ID}] PUSH error: ${err.message}`);
    }
  } else {
    // Mode lokal tanpa INGEST_URL: tetap catat snapshot agar deteksi perubahan konsisten
    state.lastPushedData = snapshot;
  }

  // Tentukan apakah siklus 5 detik berikutnya masuk mode freeze (5% peluang)
  const willFreeze = Math.random() < FREEZE_PROBABILITY;
  state.isFrozen = willFreeze;
  if (willFreeze) {
    state.freezeCount += 1;
    console.log(`❄️  [${DEVICE_ID}] FREEZE 5 detik (5% peluang) — data tidak di-generate pada siklus berikutnya`);
  }
}

// ============================================================
// HTTP SERVER STANDALONE (1 RUANGAN = 1 ENDPOINT)
// ============================================================
function setCorsHeaders(res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
}

function sendJson(res, statusCode, data) {
  res.writeHead(statusCode, {
    'Content-Type': 'application/json',
    'Access-Control-Allow-Origin': '*',
  });
  res.end(JSON.stringify(data, null, 2));
}

const server = http.createServer((req, res) => {
  const parsedUrl = url.parse(req.url, true);
  const pathname = parsedUrl.pathname;
  const method = req.method;
  const wib = getWIBTimeInfo();

  console.log(`[${wib.timeLabel}] ${method} ${pathname}`);
  setCorsHeaders(res);

  if (method === 'OPTIONS') {
    res.writeHead(200);
    res.end();
    return;
  }

  let body = '';
  req.on('data', (chunk) => { body += chunk.toString(); });
  req.on('end', () => {
    try {
      // GET /health
      if (pathname === '/health' && (method === 'GET' || method === 'HEAD')) {
        const totalCycles = state.pushCount + state.skipCount;
        return sendJson(res, 200, {
          status: 'ok',
          service: `UNILA AQI IoT Simulator — ${ROOM_NAME}`,
          deviceId: DEVICE_ID,
          roomName: ROOM_NAME,
          endpoint: `/data/${DEVICE_ID}`,
          currentTimeWIB: `${wib.dayName}, ${wib.timeLabel}`,
          currentSlotWIB: wib.slotLabel,
          isFrozen: state.isFrozen,
          anomaly: {
            mode: state.anomaly.mode,
            type: state.anomaly.type,
            tempLock: state.anomaly.tempLock,
            humLock: state.anomaly.humLock,
            remainingSec: state.anomaly.remainingSec,
          },
          push: {
            enabled: Boolean(INGEST_URL && INGEST_SECRET),
            target: INGEST_URL || null,
            intervalMs: PUSH_INTERVAL_MS,
            mode: 'exact-change-detection',
            stats: {
              totalPush: state.pushCount,
              totalSkip: state.skipCount,
              totalFreeze: state.freezeCount,
              pushRate: totalCycles > 0 ? `${((state.pushCount / totalCycles) * 100).toFixed(1)}%` : '0%',
            },
          },
        });
      }

      // GET /data/<DEVICE_ID>
      if (pathname === `/data/${DEVICE_ID}` && method === 'GET') {
        if (!state.currentData) {
          state.currentData = generateSensorReading();
          state.lastGeneratedAt = state.currentData.timestamp;
        }

        const fieldsQuery = parsedUrl.query.fields;
        const excludeQuery = parsedUrl.query.exclude;
        const hasFields = fieldsQuery !== undefined;
        const hasExclude = excludeQuery !== undefined;

        const sensorData = (hasFields || hasExclude)
          ? filterSensorData(state.currentData, fieldsQuery, excludeQuery)
          : { ...state.currentData };

        return sendJson(res, 200, {
          success: true,
          message: `Sensor data ${ROOM_NAME} (generate 1s, push 5s jika berubah)`,
          device: {
            deviceId: DEVICE_ID,
            roomName: ROOM_NAME,
            endpoint: `/data/${DEVICE_ID}`,
          },
          data: sensorData,
          metadata: {
            source: `UNILA AQI IoT Simulator (${DEVICE_ID})`,
            timezone: 'Asia/Jakarta (WIB, UTC+7)',
            wibDay: sensorData.wibDay,
            wibSlot: sensorData.wibSlot,
            generateIntervalMs: GENERATE_INTERVAL_MS,
            pushIntervalMs: PUSH_INTERVAL_MS,
            isFrozen: state.isFrozen,
            isAnomaly: sensorData.isAnomaly,
            anomalyType: sensorData.anomalyType,
            appliedFilter: {
              fields: hasFields ? fieldsQuery : null,
              exclude: hasExclude ? excludeQuery : null,
            },
            units: {
              pm25: 'μg/m³',
              pm10: 'μg/m³',
              co: 'μg/m³',
              so2: 'μg/m³',
              o3: 'μg/m³',
              no2: 'μg/m³',
              temperature: '°C',
              humidity: '%',
            },
          },
        });
      }

      // GET /status atau /status/<DEVICE_ID>
      if ((pathname === '/status' || pathname === `/status/${DEVICE_ID}`) && method === 'GET') {
        return sendJson(res, 200, {
          success: true,
          deviceId: DEVICE_ID,
          roomName: ROOM_NAME,
          endpoint: `/data/${DEVICE_ID}`,
          currentTimeWIB: `${wib.dayName}, ${wib.timeLabel}`,
          currentSlotWIB: wib.slotLabel,
          isFrozen: state.isFrozen,
          anomaly: state.anomaly,
          lastGeneratedAt: state.lastGeneratedAt,
          pushStats: {
            pushCount: state.pushCount,
            skipCount: state.skipCount,
            freezeCount: state.freezeCount,
          },
          currentData: state.currentData,
        });
      }

      // POST /force-update atau /force-update/<DEVICE_ID>
      if ((pathname === '/force-update' || pathname === `/force-update/${DEVICE_ID}`) && method === 'POST') {
        state.isFrozen = false;
        state.lastPushedData = null;
        state.currentData = generateSensorReading();
        state.lastGeneratedAt = state.currentData.timestamp;
        console.log(`🔄 [${DEVICE_ID}] Force update dipicu`);
        return sendJson(res, 200, {
          success: true,
          message: 'Force update berhasil dijalankan',
          deviceId: DEVICE_ID,
          data: state.currentData,
        });
      }

      return sendJson(res, 404, {
        success: false,
        message: `Endpoint tidak ditemukan. Simulator ini khusus untuk ruangan ${ROOM_NAME} pada endpoint /data/${DEVICE_ID}`,
        path: pathname,
      });
    } catch (error) {
      console.error(`❌ [${DEVICE_ID}] Server error:`, error);
      return sendJson(res, 500, {
        success: false,
        message: 'Internal server error',
        error: error.message,
      });
    }
  });
});

// ============================================================
// STARTUP
// ============================================================
state.currentData = generateSensorReading();
state.lastGeneratedAt = state.currentData.timestamp;

setInterval(tickGenerate, GENERATE_INTERVAL_MS);
setInterval(runPushCycle, PUSH_INTERVAL_MS);

server.listen(PORT, HOST, () => {
  const wib = getWIBTimeInfo();
  console.log(`🚀 UNILA AQI IoT Simulator Standalone — ${ROOM_NAME}`);
  console.log(`📡 Endpoint : http://${HOST}:${PORT}/data/${DEVICE_ID}`);
  console.log(`📡 Health   : http://${HOST}:${PORT}/health`);
  console.log(`🕒 Waktu WIB: ${wib.dayName}, ${wib.timeLabel} (slot ${wib.slotLabel})`);
  console.log(`⚙️  Generate : setiap 1 detik | Push: setiap 5 detik (hanya jika berubah, 5% freeze)`);
  console.log(`🚨 Anomali  : cek setiap 1 menit (4x1% peluang), durasi 1 menit, cooldown 1 menit`);
  if (INGEST_URL && INGEST_SECRET) {
    console.log(`📤 Push aktif → ${INGEST_URL}`);
  } else {
    console.log('⚠️  Push ke backend NONAKTIF — set INGEST_URL dan INGEST_SECRET untuk mengaktifkan');
  }
});