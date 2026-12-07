const fs = require('fs');
const path = require('path');

let admin = null;
try {
  admin = require('firebase-admin');
} catch (_) {
  admin = null;
}

const DEFAULT_COOLDOWN_MINUTES = 15;
const DOMINANT_LABELS = {
  pm25: 'PM2.5',
  pm10: 'PM10',
  co: 'CO',
  so2: 'SO2',
  o3: 'O3',
  no2: 'NO2',
};

function formatISPU(aqi) {
  if (typeof aqi !== 'number' || !Number.isFinite(aqi)) return '-';
  const rounded = Math.round(aqi * 100) / 100;
  return Number.isInteger(rounded)
    ? String(rounded)
    : rounded.toFixed(2).replace(/\.?0+$/, '');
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
      titlePrefix: 'Udara Tidak Sehat',
      advice: 'Kurangi aktivitas fisik berat di dalam ruangan.',
    };
  }
  if (aqi <= 300) {
    return {
      level: 2,
      key: 'sangat_tidak_sehat',
      label: 'Sangat Tidak Sehat',
      titlePrefix: 'Udara Sangat Tidak Sehat',
      advice: 'Wajib gunakan masker dan batasi durasi tatap muka.',
    };
  }
  return {
    level: 3,
    key: 'berbahaya',
    label: 'Berbahaya',
    titlePrefix: 'Udara Berbahaya',
    advice: 'Hentikan aktivitas tatap muka di ruangan ini.',
  };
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
    const buildingName = room.buildingName ? ` (${room.buildingName})` : '';
    const dominantText = aqiResult.dominant
      ? ` • Dominan ${DOMINANT_LABELS[aqiResult.dominant] || aqiResult.dominant.toUpperCase()}`
      : '';

    const title = `${severity.titlePrefix} — ${roomName}`;
    const body = `ISPU ${formatISPU(aqi)} (${severity.label})${buildingName}${dominantText}. ${severity.advice}`;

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
        buildingName: room.buildingName || '',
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