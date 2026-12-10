const fs = require('fs');
const path = require('path');

let admin = null;
try {
  admin = require('firebase-admin');
} catch (_) {
  admin = null;
}

const DEFAULT_COOLDOWN_MINUTES = 15;
const TIMEZONE = 'Asia/Jakarta';

const DOMINANT_LABELS = {
  pm25: 'PM2.5',
  pm10: 'PM10',
  co: 'CO',
  so2: 'SO2',
  o3: 'O3',
  no2: 'NO2',
};

const DOMINANT_UNITS = {
  pm25: 'µg/m³',
  pm10: 'µg/m³',
  co: 'µg/m³',
  so2: 'µg/m³',
  o3: 'µg/m³',
  no2: 'µg/m³',
};

// Disamakan persis dengan Helpers.getDetailedRecommendations() di helpers.dart
const DOMINANT_RECOMMENDATIONS = {
  pm25: {
    tidak_sehat:
      'Nyalakan air purifier dan disarankan mengenakan masker selama berada di ruangan.',
    sangat_tidak_sehat:
      'Gunakan masker selama di dalam ruangan dan atur air purifier pada kecepatan maksimum.',
    berbahaya:
      'Hentikan aktivitas tatap muka dan segera evakuasi ruangan bila diperlukan.',
  },
  pm10: {
    tidak_sehat:
      'Aktifkan air purifier dan disarankan mengenakan masker selama berada di ruangan.',
    sangat_tidak_sehat:
      'Gunakan masker, atur air purifier pada kecepatan maksimum, dan batasi aktivitas fisik di dalam ruangan.',
    berbahaya:
      'Hentikan aktivitas tatap muka, segera evakuasi ruangan, dan periksa sumber debu.',
  },
  co: {
    tidak_sehat:
      'Buka jendela dan pintu untuk ventilasi silang, lalu nyalakan exhaust fan.',
    sangat_tidak_sehat:
      'Lakukan ventilasi darurat dengan membuka seluruh akses udara dan menyalakan exhaust fan pada kecepatan maksimum.',
    berbahaya:
      'Segera evakuasi ruangan dan periksa sistem HVAC atau potensi kebocoran gas.',
  },
  so2: {
    tidak_sehat:
      'Aktifkan ventilasi atau exhaust fan, kurangi aktivitas fisik berat, dan disarankan mengenakan masker.',
    sangat_tidak_sehat:
      'Gunakan masker, maksimalkan ventilasi ruangan, dan pertimbangkan memindahkan kelas atau mengalihkannya ke daring.',
    berbahaya:
      'Segera evakuasi ruangan dan lakukan pemeriksaan terhadap sumber gas sulfur.',
  },
  no2: {
    tidak_sehat:
      'Nyalakan ventilasi atau exhaust fan, kurangi kepadatan penghuni ruangan, dan disarankan mengenakan masker.',
    sangat_tidak_sehat:
      'Gunakan masker, lakukan ventilasi darurat, dan pertimbangkan mengosongkan ruangan sementara.',
    berbahaya:
      'Segera evakuasi ruangan dan periksa sistem HVAC atau potensi kebocoran gas.',
  },
  o3: {
    tidak_sehat:
      'Kurangi aktivitas fisik berat, aktifkan air purifier bila tersedia, dan disarankan mengenakan masker.',
    sangat_tidak_sehat:
      'Gunakan masker, batasi durasi perkuliahan tatap muka, dan pertimbangkan pengalihan ke daring.',
    berbahaya:
      'Hentikan aktivitas tatap muka, segera evakuasi ruangan, dan periksa sumber ozon.',
  },
};

function normalizePollutantKey(dominant) {
  if (!dominant) return '';
  return String(dominant).toLowerCase().replace(/[^a-z0-9]/g, '');
}

function formatNumber(val) {
  if (val === null || val === undefined || val === '') return null;
  const num = typeof val === 'number' ? val : Number(val);
  if (!Number.isFinite(num)) return null;
  const rounded = Math.round(num * 100) / 100;
  return Number.isInteger(rounded)
    ? String(rounded)
    : rounded.toFixed(2).replace(/\.?0+$/, '');
}

function formatISPU(aqi) {
  return formatNumber(aqi) ?? '-';
}

function formatIndonesianDateTime(timestampMs) {
  const date = new Date(timestampMs);
  const timeStr = new Intl.DateTimeFormat('id-ID', {
    timeZone: TIMEZONE,
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  })
    .format(date)
    .replace('.', ':');

  const dayStr = new Intl.DateTimeFormat('id-ID', {
    timeZone: TIMEZONE,
    weekday: 'long',
  }).format(date);

  const dateStr = new Intl.DateTimeFormat('id-ID', {
    timeZone: TIMEZONE,
    day: 'numeric',
    month: 'long',
    year: 'numeric',
  }).format(date);

  return `${timeStr} WIB, ${dayStr}, ${dateStr}`;
}

function getSeverityInfo(aqi) {
  if (typeof aqi !== 'number' || !Number.isFinite(aqi) || aqi <= 100) {
    return { level: 0, key: 'normal' };
  }
  if (aqi <= 200) {
    return {
      level: 1,
      key: 'tidak_sehat',
      label: 'Tidak Sehat',
      advice:
        'Kurangi aktivitas fisik berat di dalam ruangan dan aktifkan air purifier bila tersedia. Pertimbangkan memindahkan kegiatan ke ruangan dengan ventilasi yang lebih baik.',
    };
  }
  if (aqi <= 300) {
    return {
      level: 2,
      key: 'sangat_tidak_sehat',
      label: 'Sangat Tidak Sehat',
      advice:
        'Gunakan masker selama berada di dalam ruangan, nyalakan air purifier pada kecepatan maksimum, dan batasi durasi perkuliahan tatap muka.',
    };
  }
  return {
    level: 3,
    key: 'berbahaya',
    label: 'Berbahaya',
    advice:
      'Hentikan seluruh aktivitas akademik tatap muka di ruangan ini dan alihkan sepenuhnya ke metode daring.',
  };
}

function getDominantInfo(dominant, currentData) {
  if (!dominant) {
    return { text: '-', value: '', unit: '' };
  }
  const key = normalizePollutantKey(dominant);
  const label = DOMINANT_LABELS[key] || String(dominant).toUpperCase();
  const dataObj =
    currentData && typeof currentData.toObject === 'function'
      ? currentData.toObject()
      : currentData;
  const rawValue =
    dataObj && typeof dataObj === 'object' ? dataObj[key] : null;
  const formattedValue = formatNumber(rawValue);
  if (formattedValue === null) {
    return { text: label, value: '', unit: '' };
  }
  const unit = DOMINANT_UNITS[key] || 'µg/m³';
  return {
    text: `${label} ${formattedValue} ${unit}`,
    value: formattedValue,
    unit,
  };
}

function getDominantRecommendation(dominant, severity) {
  const key = normalizePollutantKey(dominant);
  const pollutantAdvice = DOMINANT_RECOMMENDATIONS[key]?.[severity.key];
  return pollutantAdvice || severity.advice;
}

function sanitizeTopic(roomId) {
  return `room_${String(roomId).replace(/[^a-zA-Z0-9-_.~%]/g, '')}`;
}

class NotificationService {
  constructor() {
    this.initialized = false;
    this.enabled = false;
    // Map<roomId, { lastLevel: number, lastSentAt: number }>
    this._roomState = new Map();
  }

  getCooldownMs() {
    const minutes = Number(process.env.FCM_COOLDOWN_MINUTES);
    const effectiveMinutes =
      Number.isFinite(minutes) && minutes > 0 ? minutes : DEFAULT_COOLDOWN_MINUTES;
    return effectiveMinutes * 60 * 1000;
  }

  init() {
    if (this.initialized) return this.enabled;
    this.initialized = true;

    if (!admin) {
      console.warn(
        '⚠️  FCM nonaktif: package "firebase-admin" belum terpasang. Jalankan "npm install firebase-admin".'
      );
      return false;
    }

    try {
      if (admin.apps && admin.apps.length > 0) {
        this.enabled = true;
        console.log('✅ Firebase Admin (FCM) ready');
        return true;
      }

      let serviceAccount = null;

      // Opsi 1: JSON mentah di env FIREBASE_SERVICE_ACCOUNT_JSON
      const rawJson = (process.env.FIREBASE_SERVICE_ACCOUNT_JSON || '').trim();
      if (rawJson) {
        serviceAccount = JSON.parse(rawJson);
      } else {
        // Opsi 2: Path file di env FIREBASE_SERVICE_ACCOUNT_PATH atau default config/firebase-service-account.json
        const configuredPath = (process.env.FIREBASE_SERVICE_ACCOUNT_PATH || '').trim();
        const candidatePath = configuredPath
          ? path.resolve(configuredPath)
          : path.resolve(__dirname, '../../config/firebase-service-account.json');

        if (fs.existsSync(candidatePath)) {
          serviceAccount = JSON.parse(fs.readFileSync(candidatePath, 'utf8'));
        }
      }

      if (!serviceAccount) {
        console.warn(
          '⚠️  FCM nonaktif: file service account Firebase tidak ditemukan (letakkan di unila-aqi-backend/config/firebase-service-account.json atau set FIREBASE_SERVICE_ACCOUNT_PATH di .env).'
        );
        return false;
      }

      admin.initializeApp({
        credential: admin.credential.cert(serviceAccount),
      });

      this.enabled = true;
      console.log(
        `✅ Firebase Admin (FCM) ready (project: ${serviceAccount.project_id || 'unknown'}, cooldown: ${this.getCooldownMs() / 60000} menit)`
      );
      return true;
    } catch (error) {
      console.error('❌ Gagal inisialisasi Firebase Admin (FCM):', error.message);
      this.enabled = false;
      return false;
    }
  }

  /**
   * Evaluasi nilai ISPU ruangan dan kirim Push Notification FCM (data-only) ke topic `room_<roomId>`
   * agar aplikasi Android dapat selalu memeriksa preferensi notifikasi lokal (termasuk saat
   * background/terminated) serta menampilkan teks multi-baris penuh via BigTextStyleInformation.
   */
  async evaluateAndNotify(room, aqiResult, { bypassCooldown = false } = {}) {
    if (!this.initialized) this.init();
    if (!this.enabled || !room || !aqiResult) return { sent: false, reason: 'disabled' };

    // Ruangan yang disembunyikan global oleh admin tidak mengirim notifikasi
    if (room.isVisibleOnDashboard === false) {
      return { sent: false, reason: 'hidden_by_admin' };
    }

    const roomId = room._id ? room._id.toString() : String(room.id || '');
    if (!roomId) return { sent: false, reason: 'invalid_room_id' };

    const aqi = aqiResult.aqi;
    const severity = getSeverityInfo(aqi);
    const prev = this._roomState.get(roomId) || { lastLevel: 0, lastSentAt: 0 };
    const now = Date.now();
    const cooldownElapsed = now - prev.lastSentAt >= this.getCooldownMs();

    // Jika ISPU kembali normal (<= 100), reset lastLevel hanya setelah cooldown habis.
    // Selama cooldown masih aktif, pertahankan lastLevel agar fluktuasi di garis batas
    // (mis. 102 -> 98 -> 103) tidak dianggap eskalasi baru dan tidak memicu spam,
    // sementara kenaikan level nyata (mis. Tidak Sehat -> Sangat Tidak Sehat) tetap terkirim.
    if (severity.level === 0) {
      if (prev.lastLevel !== 0 && cooldownElapsed) {
        this._roomState.set(roomId, { lastLevel: 0, lastSentAt: prev.lastSentAt });
      }
      return { sent: false, reason: 'normal_aqi' };
    }

    const isEscalation = severity.level > prev.lastLevel;

    if (!bypassCooldown && !isEscalation && !cooldownElapsed) {
      return { sent: false, reason: 'cooldown' };
    }

    const topic = sanitizeTopic(roomId);
    const roomName = room.name || 'Ruangan';
    const buildingName = (room.buildingName || '').trim();
    const locationLine = buildingName ? `${roomName} | ${buildingName}` : roomName;
    const dominantInfo = getDominantInfo(aqiResult.dominant, room.currentData);
    const recommendation = getDominantRecommendation(aqiResult.dominant, severity);
    const formattedDateTime = formatIndonesianDateTime(now);

    const title = `Udara ${severity.label} | ${roomName}`;
    const body = [
      locationLine,
      formattedDateTime,
      `ISPU ${formatISPU(aqi)} | Dominan ${dominantInfo.text}`,
      '',
      recommendation,
    ].join('\n');

    // Kirim sebagai pesan FCM data-only (tanpa blok `notification`) agar
    // firebaseMessagingBackgroundHandler di Flutter bisa menyaring preferensi
    // lokal secara instan di background/terminated sekaligus merender BigTextStyle.
    const message = {
      topic,
      data: {
        type: 'aqi_alert',
        title,
        body,
        roomId,
        roomName,
        buildingName,
        aqi: formatISPU(aqi),
        category: severity.key,
        dominant: aqiResult.dominant || '',
        dominantValue: dominantInfo.value,
        dominantUnit: dominantInfo.unit,
        timestamp: new Date(now).toISOString(),
      },
      android: {
        priority: 'high',
      },
    };

    try {
      const messageId = await admin.messaging().send(message);
      this._roomState.set(roomId, { lastLevel: severity.level, lastSentAt: now });
      console.log(
        `🔔 FCM terkirim → topic "${topic}" | ${title} | ISPU=${formatISPU(aqi)} (id: ${messageId})`
      );
      return { sent: true, messageId, topic };
    } catch (error) {
      console.error(`❌ Gagal kirim FCM ke topic "${topic}":`, error.message);
      return { sent: false, reason: 'send_error', error: error.message };
    }
  }
}

const notificationService = new NotificationService();
module.exports = notificationService;