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

const DOMINANT_RECOMMENDATIONS = {
  pm25: {
    tidak_sehat:
      'Gunakan masker (N95/KN95) bila sensitif, tutup celah udara dari luar, dan nyalakan air purifier.',
    sangat_tidak_sehat:
      'Wajib gunakan masker N95/KN95, nyalakan air purifier kecepatan maksimum, dan batasi durasi tatap muka.',
    berbahaya:
      'Hentikan aktivitas tatap muka di ruangan ini. Segera evakuasi ke area berudara bersih dan gunakan masker N95/KN95.',
  },
  pm10: {
    tidak_sehat:
      'Gunakan masker untuk mencegah iritasi saluran napas dan kurangi aktivitas yang memicu debu di ruangan.',
    sangat_tidak_sehat:
      'Wajib gunakan masker, tutup pintu/jendela dari sumber debu luar, dan batasi durasi berada di ruangan.',
    berbahaya:
      'Hentikan aktivitas tatap muka di ruangan ini. Segera tinggalkan ruangan dan hindari paparan debu.',
  },
  co: {
    tidak_sehat:
      'Segera buka pintu dan jendela untuk ventilasi maksimal serta periksa sumber gas buang di sekitar ruangan.',
    sangat_tidak_sehat:
      'Segera keluar ruangan ke area terbuka berudara segar. Masker tidak menyaring gas CO—buka seluruh ventilasi.',
    berbahaya:
      'Bahaya keracunan CO! Hentikan aktivitas dan evakuasi segera ke udara terbuka. Cari bantuan medis bila pusing atau mual.',
  },
  so2: {
    tidak_sehat:
      'Penderita asma atau gangguan pernapasan disarankan meninggalkan ruangan. Periksa ventilasi dan sumber bau menyengat.',
    sangat_tidak_sehat:
      'Batasi durasi di ruangan, tutup jalur masuk gas dari luar, dan pindahkan kelompok rentan ke ruangan lain.',
    berbahaya:
      'Hentikan aktivitas tatap muka dan segera evakuasi dari ruangan untuk menghindari iritasi saluran napas berat.',
  },
  o3: {
    tidak_sehat:
      'Kurangi aktivitas fisik berat di ruangan dan matikan perangkat elektronik/ionizer yang berpotensi memicu ozon.',
    sangat_tidak_sehat:
      'Batasi durasi tatap muka, matikan sumber penghasil ozon, dan perbaiki sirkulasi udara ruangan.',
    berbahaya:
      'Hentikan aktivitas tatap muka dan segera tinggalkan ruangan untuk mencegah gangguan pernapasan akut.',
  },
  no2: {
    tidak_sehat:
      'Tingkatkan sirkulasi udara bersih dan jauhkan penderita asma atau saluran napas sensitif dari ruangan ini.',
    sangat_tidak_sehat:
      'Batasi durasi tatap muka, periksa potensi masuknya asap kendaraan/pembakaran, dan pindahkan kelompok rentan.',
    berbahaya:
      'Hentikan aktivitas tatap muka dan segera evakuasi dari ruangan untuk mencegah iritasi paru-paru berat.',
  },
};

function formatISPU(aqi) {
  if (typeof aqi !== 'number' || !Number.isFinite(aqi)) return '-';
  const rounded = Math.round(aqi * 100) / 100;
  return Number.isInteger(rounded)
    ? String(rounded)
    : rounded.toFixed(2).replace(/\.?0+$/, '');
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
      advice: 'Kurangi aktivitas fisik berat di dalam ruangan.',
    };
  }
  if (aqi <= 300) {
    return {
      level: 2,
      key: 'sangat_tidak_sehat',
      label: 'Sangat Tidak Sehat',
      advice: 'Wajib gunakan masker dan batasi durasi tatap muka.',
    };
  }
  return {
    level: 3,
    key: 'berbahaya',
    label: 'Berbahaya',
    advice: 'Hentikan aktivitas tatap muka di ruangan ini.',
  };
}

function getDominantLabel(dominant) {
  if (!dominant) return '-';
  const key = String(dominant).toLowerCase();
  return DOMINANT_LABELS[key] || String(dominant).toUpperCase();
}

function getDominantRecommendation(dominant, severity) {
  const key = dominant ? String(dominant).toLowerCase() : '';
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
   * Evaluasi nilai ISPU ruangan dan kirim Push Notification FCM ke topic `room_<roomId>`
   * bila memenuhi aturan:
   * 1. Ruangan tampil di dashboard (`isVisibleOnDashboard !== false`)
   * 2. ISPU >= 101 (Tidak Sehat / Sangat Tidak Sehat / Berbahaya)
   * 3. Terjadi kenaikan level bahaya ATAU cooldown per ruangan sudah lewat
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
    const locationText = buildingName ? `${roomName}, ${buildingName}` : roomName;
    const dominantLabel = getDominantLabel(aqiResult.dominant);
    const recommendation = getDominantRecommendation(aqiResult.dominant, severity);
    const formattedDateTime = formatIndonesianDateTime(now);

    const title = `Udara ${severity.label} • ${roomName}`;
    const body = [
      `Udara ${severity.label} terdeteksi di ${locationText} pada:`,
      '',
      formattedDateTime,
      `ISPU ${formatISPU(aqi)}`,
      `Dominan ${dominantLabel}`,
      '',
      recommendation,
    ].join('\n');

    const message = {
      topic,
      notification: {
        title,
        body,
      },
      data: {
        type: 'aqi_alert',
        roomId,
        roomName,
        buildingName,
        aqi: formatISPU(aqi),
        category: severity.key,
        dominant: aqiResult.dominant || '',
        timestamp: new Date(now).toISOString(),
      },
      android: {
        priority: 'high',
        notification: {
          channelId: 'unila_aqi_alerts',
          sound: 'default',
          clickAction: 'FLUTTER_NOTIFICATION_CLICK',
        },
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