const axios = require('axios');
const crypto = require('crypto');
const Room = require('../models/Room');
const IoTDevice = require('../models/IoTDevice');
const { formatLastEdited } = require('../utils/editAudit');
const SensorData = require('../models/SensorData');
const { calculateAQI } = require('../utils/aqiCalculator');
const notificationService = require('./notificationService');
const memoryCache = require('../utils/memoryCache');

// Helper border — dipakai konsisten di semua log blok
const BORDER_TOP = '┌────────────────────────────────────────────────────────────────────────────────────';
const BORDER_BOTTOM = '└────────────────────────────────────────────────────────────────────────────────────';
const SEPARATOR = '======================================================================================================================';

const LOG_TIME_ZONE = 'Asia/Jakarta';
const LOG_TIME_FORMATTER = new Intl.DateTimeFormat('en-GB', {
  timeZone: LOG_TIME_ZONE,
  hour: '2-digit',
  minute: '2-digit',
  second: '2-digit',
  hour12: false,
});

/** "19:47:45" dalam WIB */
function formatLogTime(date = new Date()) {
  const parts = LOG_TIME_FORMATTER.formatToParts(date);
  const pick = (type) => parts.find((p) => p.type === type)?.value ?? '00';
  return `${pick('hour')}:${pick('minute')}:${pick('second')}`;
}

/** "Senin, 18 November 2026" dalam WIB */
function formatLogDate(date = new Date()) {
  return new Intl.DateTimeFormat('id-ID', {
    timeZone: LOG_TIME_ZONE,
    weekday: 'long',
    day: 'numeric',
    month: 'long',
    year: 'numeric',
  }).format(date);
}

/** "19:47:45 WIB (Senin, 18 November 2026)" */
function formatLogDateTime(date = new Date()) {
  return `${formatLogTime(date)} WIB (${formatLogDate(date)})`;
}

// Interval pengecekan aktif (probe HTTP) status semua device IoT di background
const HEALTH_CHECK_INTERVAL_MS = 5 * 1000;
// Timeout probe HTTP per percobaan (harus < HEALTH_CHECK_INTERVAL_MS agar tidak menumpuk)
const PROBE_TIMEOUT_MS = 3500;
// Jeda singkat sebelum konfirmasi ulang saat probe gagal (mencegah kedipan offline sesaat)
const PROBE_RETRY_DELAY_MS = 400;
// Grace period jika device baru saja mengirim push valid saat probe berlangsung
const RECENT_PUSH_GRACE_MS = 2500;

// Parameter untuk pull on-demand (tombol refresh — cepat & responsif)
const PULL_TIMEOUT_MS = 2500;
const PULL_MAX_ATTEMPTS = 1;
const PULL_RETRY_DELAY_MS = 0;

const SENSOR_KEYS = [
  'pm25', 'pm10', 'co', 'so2', 'o3', 'no2',
  'temperature', 'humidity',
];

const SENSOR_KEY_ALIASES = {
  'pm2.5': 'pm25',
  'pm_25': 'pm25',
  'pm_10': 'pm10',
  temp: 'temperature',
  suhu: 'temperature',
  rh: 'humidity',
  kelembaban: 'humidity',
  kelembapan: 'humidity',
};

const KNOWN_FIELDS = ['aqi', ...SENSOR_KEYS];

const optNum = (v) =>
  typeof v === 'number' && Number.isFinite(v) ? v : null;

function isValidIoTData(data) {
  if (!data || typeof data !== 'object') return false;
  return KNOWN_FIELDS.some((k) => k in data);
}

function parseFieldList(rawParam) {
  return new Set(
    String(rawParam)
      .split(',')
      .map((s) => s.trim().toLowerCase())
      .filter(Boolean)
      .map((s) => SENSOR_KEY_ALIASES[s] || s)
  );
}

/**
 * Terapkan filter query string `?fields=...` dan/atau `?exclude=...` yang dikonfigurasi
 * pada `device.apiEndpoint` (mis. `https://.../data/h18?exclude=so2,o3,no2` atau
 * `?fields=pm25,pm10,temperature,humidity`).
 * Key yang di-filter diset ke `null` sehingga konsisten antara push otomatis dan pull/refresh.
 */
function applyEndpointFilter(apiEndpoint, data) {
  if (!data || typeof data !== 'object' || typeof apiEndpoint !== 'string' || !apiEndpoint.trim()) {
    return data;
  }

  let searchParams;
  try {
    searchParams = new URL(apiEndpoint.trim()).searchParams;
  } catch (_) {
    return data;
  }

  const hasFields = searchParams.has('fields');
  const hasExclude = searchParams.has('exclude');
  if (!hasFields && !hasExclude) {
    return data;
  }

  const result = { ...data };

  if (hasFields) {
    const allowed = parseFieldList(searchParams.get('fields'));
    for (const key of SENSOR_KEYS) {
      if (!allowed.has(key)) {
        result[key] = null;
      }
    }
  }

  if (hasExclude) {
    const excluded = parseFieldList(searchParams.get('exclude'));
    for (const key of SENSOR_KEYS) {
      if (excluded.has(key)) {
        result[key] = null;
      }
    }
  }

  return result;
}

/**
 * Normalisasi endpoint untuk pencocokan: lowercase, tanpa trailing slash dan tanpa query string.
 * Mengembalikan null bila string bukan URL yang valid.
 */
function normalizeEndpoint(raw) {
  if (typeof raw !== 'string' || !raw.trim()) return null;
  try {
    const u = new URL(raw.trim());
    const path = u.pathname.replace(/\/+$/, '');
    return `${u.protocol}//${u.host}${path}`.toLowerCase();
  } catch (_) {
    return null;
  }
}

/** Bangun URL /health dari apiEndpoint untuk probe status cepat. */
function buildHealthUrl(apiEndpoint) {
  if (typeof apiEndpoint !== 'string' || !apiEndpoint.trim()) return null;
  try {
    const u = new URL(apiEndpoint.trim());
    return `${u.protocol}//${u.host}/health`;
  } catch (_) {
    return null;
  }
}

/** Segmen terakhir path (tanpa query/hash), lowercase. Tetap bekerja pada endpoint yang rusak. */
function lastPathSegment(raw) {
  if (typeof raw !== 'string') return null;
  const withoutQuery = raw.trim().split(/[?#]/)[0];
  const seg = withoutQuery.replace(/\/+$/, '').split('/').pop();
  return seg ? seg.toLowerCase() : null;
}

class IoTService {
  constructor() {
    this.isRunning = false;
    this.io = null;
    this._healthTimer = null;
    this._isCheckingStatus = false;
    this._statusCheckChain = Promise.resolve();
    this._lastPushByDeviceId = new Map();
    this.stats = {
      pushAccepted: 0,
      pushRejected: 0,
      lastPushAt: null,
    };
  }

  start(io) {
    if (this.isRunning) {
      console.log('⚠️ IoT Service is already running');
      return;
    }

    this.io = io;

    // Pengecekan aktif otomatis: probe endpoint semua device tiap 5 detik
    // sehingga device yang di-suspend/down langsung berubah offline dan
    // saat hidup kembali langsung berubah online secara otomatis.
    this._healthTimer = setInterval(() => {
      this._runAutoHealthCheck().catch((e) =>
        console.error('❌ Auto health check error:', e.message)
      );
    }, HEALTH_CHECK_INTERVAL_MS);

    // Jalankan sekali saat startup
    this._runAutoHealthCheck().catch(() => {});

    this.isRunning = true;
    console.log(
      `🚀 IoT Service started (mode: device push, auto health probe setiap ${HEALTH_CHECK_INTERVAL_MS / 1000} detik)`
    );

    if (!process.env.INGEST_SECRET) {
      console.warn('⚠️  INGEST_SECRET belum diset — push dari device akan ditolak');
    }
  }

  stop() {
    if (this._healthTimer) {
      clearInterval(this._healthTimer);
      this._healthTimer = null;
    }
    this.isRunning = false;
    console.log('⏹️ IoT Service stopped');
  }

  // ============================================================
  // AUTH PUSH
  // ============================================================
  verifySecret(provided) {
    const expected = process.env.INGEST_SECRET;
    if (!expected || typeof provided !== 'string') return false;

    const a = Buffer.from(provided);
    const b = Buffer.from(expected);
    if (a.length !== b.length) return false;
    return crypto.timingSafeEqual(a, b);
  }

  /**
   * Header autentikasi untuk request keluar (health probe & pull on-demand) ke simulator IoT.
   * Memakai `IOT_API_KEY` bila dikonfigurasi, atau fallback ke `INGEST_SECRET`
   * agar hardening simulator bisa diaktifkan tanpa memecahkan pull/probe yang ada.
   */
  _getDeviceRequestHeaders() {
    const apiKey = (process.env.IOT_API_KEY || process.env.INGEST_SECRET || '').trim();
    return apiKey ? { 'X-API-Key': apiKey } : {};
  }

  /**
   * Cari device berdasarkan endpoint.
   * 1) Cocok persis (setelah normalisasi).
   * 2) Bila tidak ada, cocok berdasarkan segmen terakhir URL, asalkan unik.
   */
  async findDeviceByEndpoint(endpoint) {
    const target = normalizeEndpoint(endpoint);
    if (!target) return null;

    const devices = await IoTDevice.find({});
    return (
      devices.find((d) => normalizeEndpoint(d.apiEndpoint) === target) || null
    );
  }

  // ============================================================
  // PUSH — jalur utama: device → backend
  // ============================================================
  async ingestPush({ endpoint, data } = {}) {
    if (typeof endpoint !== 'string' || !endpoint.trim()) {
      this.stats.pushRejected++;
      return { success: false, status: 400, message: 'endpoint wajib diisi' };
    }

    const device = await this.findDeviceByEndpoint(endpoint);
    if (!device) {
      this.stats.pushRejected++;
      console.log(BORDER_TOP);
      console.log(`❌ Push ditolak: endpoint tidak terdaftar (${endpoint})`);
      console.log(BORDER_BOTTOM);
      return { success: false, status: 404, message: 'Device tidak terdaftar' };
    }

    if (!isValidIoTData(data)) {
      this.stats.pushRejected++;
      this._printPushLog({
        deviceName: device.name,
        endpoint: device.apiEndpoint,
        success: false,
        error: 'Invalid IoT data structure',
      });
      return { success: false, status: 400, message: 'Payload data tidak valid' };
    }

    try {
      const { roomLogs, roomCount } = await this._applyDeviceReading(device, data);

      this.stats.pushAccepted++;
      this.stats.lastPushAt = new Date();

      this._printPushLog({
        deviceName: device.name,
        endpoint: device.apiEndpoint,
        success: true,
        roomLogs,
      });

      return { success: true, status: 200, roomCount };
    } catch (error) {
      this.stats.pushRejected++;
      this._printPushLog({
        deviceName: device.name,
        endpoint: device.apiEndpoint,
        success: false,
        error: error.message,
      });
      return { success: false, status: 500, message: 'Gagal memproses data device' };
    }
  }

  // ============================================================
  // PENERAPAN DATA KE RUANGAN (dipakai push dan pull)
  // ============================================================
  async _applyDeviceReading(device, iotData, rooms = null) {
    const now = new Date();
    const deviceId = device._id.toString();

    // Terapkan filter ?fields=... / ?exclude=... dari konfigurasi endpoint device
    const filteredData = applyEndpointFilter(device.apiEndpoint, iotData);

    // Catat waktu push/pull sukses terakhir untuk mencegah race condition
    // dengan probe health check yang mungkin sedang berjalan paralel.
    this._lastPushByDeviceId.set(deviceId, now.getTime());

    await IoTDevice.updateOne(
      { _id: device._id },
      { $set: { status: 'online', lastUpdate: now, updatedAt: now } }
    );
    device.status = 'online';
    device.lastUpdate = now;
    device.updatedAt = now;

    // Broadcast status online + waktu update terbaru secara realtime
    this.broadcastDeviceStatus(device);

    const targets =
      rooms ?? (await Room.find({ iotDeviceId: deviceId }));

    const roomLogs = [];
    for (const room of targets) {
      const { logs } = await this._applyRoomReading(room, filteredData, device.name);
      roomLogs.push(...logs);
    }

    return { roomLogs, roomCount: targets.length, filteredData };
  }

  async _applyRoomReading(room, iotData, deviceName) {
    const logs = [];
    try {
      if (room.demoMode) {
        logs.push(`ℹ️  Skipping room ${room.name} (demoMode active)`);
        return { logs };
      }

      const pm25 = optNum(iotData.pm25);
      const pm10 = optNum(iotData.pm10);
      const co = optNum(iotData.co);
      const so2 = optNum(iotData.so2);
      const o3 = optNum(iotData.o3);
      const no2 = optNum(iotData.no2);
      const temperature = optNum(iotData.temperature);
      const humidity = optNum(iotData.humidity);

      const aqiResult = calculateAQI(pm25, pm10, co, so2, o3, no2);
      const now = new Date();

      room.currentAQI = aqiResult.aqi;
      room.currentData = {
        pm25, pm10, co, so2, o3, no2,
        temperature, humidity,
        updatedAt: now,
      };
      room.updatedAt = now;

      await Room.updateOne(
        { _id: room._id },
        {
          $set: {
            currentAQI: aqiResult.aqi,
            currentData: room.currentData,
            updatedAt: now,
          },
        }
      );
      memoryCache.invalidate('rooms:public');

      // Broadcast lebih dulu agar layar terbarui secepat mungkin
      this.broadcastRoomUpdate(room, 'iot', deviceName);

      // Evaluasi & kirim FCM push notification jika ISPU >= 101 (non-blocking)
      notificationService.evaluateAndNotify(room, aqiResult).catch((err) => {
        console.error('❌ FCM evaluate error:', err.message);
      });
      logs.push(`📢 Broadcast IoT update for room ${room.name}: AQI ${room.currentAQI}`);

      await SensorData.create({
        roomId: room._id,
        roomName: room.name,
        buildingName: room.buildingName,
        aqi: aqiResult.aqi,
        pm25, pm10, co, so2, o3, no2,
        temperature, humidity,
        category: aqiResult.category,
        timestamp: now,
        isAnomaly: iotData.isAnomaly === true,
        anomalyType: iotData.anomalyType || null,
      });
      memoryCache.invalidate(`sensor:${room._id.toString()}:24h`);

      if (aqiResult.aqi == null) {
        logs.push(
          `ℹ️  IoT room ${room.name} (device ${deviceName}): tidak ada data valid — status no_data`
        );
      } else if (aqiResult.aqi > 100) {
        logs.push(
          `🚨 HIGH AQI in ${room.name} (IoT ${deviceName}): ${aqiResult.aqi} (${aqiResult.category})`
        );
      } else {
        logs.push(
          `✅ IoT room ${room.name}: AQI ${aqiResult.aqi}, ` +
            `PM2.5=${pm25}, PM10=${pm10}, CO=${co}, ` +
            `SO2=${so2}, O3=${o3}, NO2=${no2}, Suhu=${temperature}, RH=${humidity}`
        );
      }

      if (aqiResult.dominant) {
        const dominantLabel = this._dominantLabel(aqiResult);
        logs.push(
          `⚠️  DOMINAN ${aqiResult.dominant.toUpperCase()} in ${room.name}: AQI ${aqiResult.aqi} (${dominantLabel})`
        );
      }

      return { logs };
    } catch (error) {
      logs.push(`❌ Error updating IoT room ${room.name}: ${error.message}`);
      return { logs };
    }
  }

  _dominantLabel(aqiResult) {
    if (!aqiResult || !aqiResult.dominant) return null;
    return (
      {
        pm25: `PM2.5 (ISPU=${aqiResult.ispuPM25})`,
        pm10: `PM10 (ISPU=${aqiResult.ispuPM10})`,
        co:   `CO (ISPU=${aqiResult.ispuCO})`,
        so2:  `SO2 (ISPU=${aqiResult.ispuSO2})`,
        o3:   `O3 (ISPU=${aqiResult.ispuO3})`,
        no2:  `NO2 (ISPU=${aqiResult.ispuNO2})`,
      }[aqiResult.dominant] || aqiResult.dominant
    );
  }

  // ============================================================
  // REALTIME — broadcast ke semua client (dashboard, kelola ruangan, detail, device IoT)
  // ============================================================
  broadcastDeviceStatus(device) {
    if (!this.io || !device) return;

    const deviceId = device._id ? device._id.toString() : device.id;
    this.io.emit('iot-device-status', {
      deviceId,
      name: device.name,
      status: device.status,
      lastUpdate: device.lastUpdate || null,
      updatedAt: device.updatedAt || new Date(),
      timestamp: new Date(),
    });
  }

  broadcastDeviceEvent(action, device, auditMeta = null) {
    if (!this.io || !device) return;

    const deviceId = device._id ? device._id.toString() : device.id;
    const timestamp = new Date();
    const baseDevice = {
      id: deviceId,
      name: device.name,
      status: device.status || 'offline',
      lastUpdate: device.lastUpdate || null,
      createdAt: device.createdAt || timestamp,
      updatedAt: device.updatedAt || timestamp,
    };

    const formattedForSuperAdmin = formatLastEdited(device, { includeAdminId: true });
    const formattedForAdmin = formatLastEdited(device, { includeAdminId: false });
    const hasBeenEdited =
      typeof auditMeta?.hasBeenEdited === 'boolean'
        ? auditMeta.hasBeenEdited
        : action === 'updated';
    const createdBySuperAdmin =
      auditMeta && Object.prototype.hasOwnProperty.call(auditMeta, 'createdBySuperAdmin')
        ? auditMeta.createdBySuperAdmin
        : (action === 'created' ? (formattedForSuperAdmin.lastEditedBy || null) : undefined);
    const createdByAdmin =
      auditMeta && Object.prototype.hasOwnProperty.call(auditMeta, 'createdByAdmin')
        ? auditMeta.createdByAdmin
        : (action === 'created' ? (formattedForAdmin.lastEditedBy || null) : undefined);

    const superAdminDevice = {
      ...baseDevice,
      description: device.description ?? null,
      apiEndpoint: device.apiEndpoint,
      hasBeenEdited,
      lastEditedAt: formattedForSuperAdmin.lastEditedAt || null,
      lastEditedBy: formattedForSuperAdmin.lastEditedBy || null,
    };
    if (createdBySuperAdmin !== undefined) {
      superAdminDevice.createdBy = createdBySuperAdmin;
    }

    const adminDevice = {
      ...baseDevice,
      description: device.description ?? null,
      apiEndpoint: device.apiEndpoint,
      hasBeenEdited,
      lastEditedAt: formattedForAdmin.lastEditedAt || null,
      lastEditedBy: formattedForAdmin.lastEditedBy || null,
    };
    if (createdByAdmin !== undefined) {
      adminDevice.createdBy = createdByAdmin;
    }

    // Super Admin menerima audit edit beserta ID akun pengedit (jika ada).
    this.io.to('super_admins').emit('iot-device-updated', {
      action,
      deviceId,
      device: superAdminDevice,
      timestamp,
    });

    // Admin biasa menerima audit edit tanpa ID akun.
    this.io.to('admins').except('super_admins').emit('iot-device-updated', {
      action,
      deviceId,
      device: adminDevice,
      timestamp,
    });

    // Klien publik tetap menerima nama & status agar RoomProvider tersinkron tanpa membocorkan URL device.
    this.io.except('admins').emit('iot-device-updated', {
      action,
      deviceId,
      device: baseDevice,
      timestamp,
    });
  }

  broadcastRoomUpdate(room, source = 'iot', deviceName = null) {
    if (!this.io) return;

    const roomId = room._id.toString();
    const isVisible = room.isVisibleOnDashboard !== false;
    const cd = room.currentData || {};

    const payload = {
      type: 'room-data-updated',
      roomId,
      aqi: room.currentAQI,
      building: room.buildingName,
      timestamp: new Date(),
      source,
      deviceName,
      room: {
        id: roomId,
        name: room.name,
        buildingId: room.building ? room.building.toString() : null,
        buildingName: room.buildingName,
        isVisibleOnDashboard: isVisible,
        currentAQI: room.currentAQI,
        currentData: {
          pm25: cd.pm25 ?? null,
          pm10: cd.pm10 ?? null,
          co: cd.co ?? null,
          so2: cd.so2 ?? null,
          o3: cd.o3 ?? null,
          no2: cd.no2 ?? null,
          temperature: cd.temperature ?? null,
          humidity: cd.humidity ?? null,
          updatedAt: cd.updatedAt ?? null,
        },
        createdAt: room.createdAt,
        updatedAt: room.updatedAt,
      },
    };

    // Ruangan yang disembunyikan hanya di-broadcast ke socket admin terverifikasi.
    const target = isVisible ? this.io : this.io.to('admins');
    target.emit('dashboard-update', payload);
  }

  // ============================================================
  // AUTO HEALTH PROBE — deteksi otomatis online/offline setiap 5 detik
  // ============================================================
  async _runAutoHealthCheck() {
    if (this._isCheckingStatus) return;
    this._isCheckingStatus = true;
    try {
      const devices = await IoTDevice.find({});
      if (devices.length === 0) return;
      await this.checkDeviceStatus(devices);
    } finally {
      this._isCheckingStatus = false;
    }
  }

  /**
   * Satu percobaan probe HTTP ke endpoint device:
   * - Coba GET /health terlebih dahulu (ringan & cepat).
   * - Bila /health mengembalikan 404/405 (bukan simulator standar), fallback ke apiEndpoint.
   * - Hanya dianggap online bila status 2xx dan respons JSON valid (bukan halaman HTML error/suspend).
   * - Segala error jaringan, timeout, 4xx, atau 5xx (termasuk 503 Render suspended) → false.
   */
  async _probeDeviceOnce(device) {
    if (!device || !device.apiEndpoint) return false;
    const healthUrl = buildHealthUrl(device.apiEndpoint);
    const headers = this._getDeviceRequestHeaders();

    if (healthUrl) {
      try {
        const res = await axios.get(healthUrl, {
          timeout: PROBE_TIMEOUT_MS,
          headers,
          validateStatus: () => true,
        });
        if (res.status >= 200 && res.status < 300) {
          if (res.data && typeof res.data === 'object') {
            return true;
          }
          // Respons HTML (mis. halaman suspend/proxy) bukan server IoT aktif
          return false;
        }
        // 5xx (termasuk 503 Render suspended) atau error lain selain 404/405 → langsung gagal
        if (res.status !== 404 && res.status !== 405) {
          return false;
        }
      } catch (_) {
        return false;
      }
    }

    try {
      const res = await axios.get(device.apiEndpoint, {
        timeout: PROBE_TIMEOUT_MS,
        headers,
        validateStatus: () => true,
      });
      if (res.status >= 200 && res.status < 300) {
        return Boolean(res.data && typeof res.data === 'object');
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /**
   * Probe status online/offline dengan 1x konfirmasi ulang cepat (400 ms) bila
   * percobaan pertama gagal. Mencegah kedipan offline sesaat akibat gangguan
   * jaringan/proxy sementara, namun tetap cepat mendeteksi server suspended (<1 detik).
   */
  async probeDeviceOnline(device, { retryOnFail = true } = {}) {
    const firstOk = await this._probeDeviceOnce(device);
    if (firstOk || !retryOnFail) return firstOk;

    await new Promise((r) => setTimeout(r, PROBE_RETRY_DELAY_MS));
    return this._probeDeviceOnce(device);
  }

  /**
   * Dipakai oleh auto health check (tiap 5 detik), GET /api/iot-devices?live=true
   * (saat halaman dibuka / tombol refresh AppBar), serta saat tambah/edit device.
   * Diserialisasi lewat `_statusCheckChain` agar pengecekan otomatis dan manual
   * tidak saling balapan menimpa status dengan data usang.
   */
  checkDeviceStatus(devices) {
    if (!devices || devices.length === 0) return Promise.resolve([]);

    const run = this._statusCheckChain.then(
      () => this._performStatusCheck(devices),
      () => this._performStatusCheck(devices)
    );
    this._statusCheckChain = run.then(
      () => undefined,
      () => undefined
    );
    return run;
  }

  async _performStatusCheck(devices) {
    const probeStartedAt = Date.now();
    const probeResults = await Promise.all(
      devices.map(async (d) => ({
        device: d,
        isOnline: await this.probeDeviceOnline(d, { retryOnFail: true }),
      }))
    );

    // Ambil status terbaru dari DB setelah probe selesai agar tidak menimpa
    // pembaruan status yang baru saja terjadi dari push simulator.
    const ids = devices.map((d) => d._id);
    const latestDocs = await IoTDevice.find({ _id: { $in: ids } })
      .select('_id status lastUpdate')
      .lean();
    const latestStatusById = new Map(
      latestDocs.map((doc) => [doc._id.toString(), doc.status])
    );

    const now = new Date();
    const nowMs = now.getTime();
    const updates = [];
    const ops = [];
    const changedDevices = [];

    for (const { device: d, isOnline } of probeResults) {
      const id = d._id.toString();
      const currentStatus = latestStatusById.get(id) ?? d.status;
      const lastPushAt = this._lastPushByDeviceId.get(id) || 0;

      // Bila probe gagal namun device baru saja mengirim push valid saat probe
      // berlangsung (atau dalam 2.5 detik terakhir), pertahankan status online
      // agar tidak terjadi kedipan offline → online sepersekian milidetik.
      let effectiveOnline = isOnline;
      if (
        !effectiveOnline &&
        (lastPushAt >= probeStartedAt || nowMs - lastPushAt < RECENT_PUSH_GRACE_MS)
      ) {
        effectiveOnline = true;
      }

      const next = effectiveOnline ? 'online' : 'offline';
      updates.push({ id, status: next });

      if (currentStatus !== next) {
        ops.push({
          updateOne: {
            filter: { _id: d._id },
            update: { $set: { status: next, updatedAt: now } },
          },
        });
        d.status = next;
        d.updatedAt = now;
        changedDevices.push(d);
      } else {
        d.status = currentStatus;
      }
    }

    if (ops.length > 0) {
      try {
        await IoTDevice.bulkWrite(ops);
        changedDevices.forEach((d) => {
          const icon = d.status === 'online' ? '🟢' : '🔴';
          console.log(
            `${icon} Device ${d.name} (${d.apiEndpoint}) → ${d.status.toUpperCase()} [${formatLogTime(now)} WIB]`
          );
          this.broadcastDeviceStatus(d);
        });
      } catch (err) {
        console.error('❌ bulkWrite status check failed:', err.message);
      }
    }

    return updates;
  }

  // ============================================================
  // PULL ON-DEMAND — dipakai tombol refresh
  // ============================================================
  async _getWithRetry(url, timeoutMs = PULL_TIMEOUT_MS) {
    const headers = this._getDeviceRequestHeaders();
    let lastError;
    for (let attempt = 1; attempt <= PULL_MAX_ATTEMPTS; attempt++) {
      try {
        return await axios.get(url, { timeout: timeoutMs, headers });
      } catch (err) {
        lastError = err;
        if (attempt < PULL_MAX_ATTEMPTS) {
          await new Promise((r) => setTimeout(r, PULL_RETRY_DELAY_MS));
        }
      }
    }
    throw lastError;
  }

  /**
   * Tarik data dari device sekali. Bila gagal dijangkau (suspended/down/timeout/error),
   * langsung tandai offline dan broadcast status agar UI langsung terbarui.
   */
  async pullDevice(device, rooms = null) {
    const base = { deviceName: device.name, endpoint: device.apiEndpoint };

    try {
      const response = await this._getWithRetry(device.apiEndpoint);

      if (response.data?.success !== true) {
        await this._markDeviceOffline(device);
        return { ...base, success: false, error: 'Device did not return success' };
      }

      const iotData = response.data.data;
      if (!isValidIoTData(iotData)) {
        await this._markDeviceOffline(device);
        return { ...base, success: false, error: 'Invalid IoT data structure' };
      }

      const { roomLogs, filteredData } = await this._applyDeviceReading(device, iotData, rooms);
      return { ...base, success: true, roomLogs, iotData: filteredData };
    } catch (error) {
      await this._markDeviceOffline(device);
      return { ...base, success: false, error: error.message };
    }
  }

  async _markDeviceOffline(device) {
    if (!device || device.status === 'offline') return;
    const now = new Date();
    try {
      await IoTDevice.updateOne(
        { _id: device._id },
        { $set: { status: 'offline', updatedAt: now } }
      );
      device.status = 'offline';
      device.updatedAt = now;
      console.log(`🔴 Device ${device.name} tidak dapat dihubungi → OFFLINE [${formatLogTime(now)} WIB]`);
      this.broadcastDeviceStatus(device);
    } catch (_) {}
  }

  async forcePollAll() {
    try {
      const devices = await IoTDevice.find({});
      if (devices.length === 0) {
        console.log('ℹ️ No IoT devices to poll');
        return { success: true, message: 'No IoT devices to poll', count: 0 };
      }

      const results = await Promise.all(devices.map((d) => this.pullDevice(d)));
      this._printBatch(results);

      const successful = results.filter((r) => r.success).length;
      return {
        success: true,
        message: 'Force poll completed',
        polled: devices.length,
        successful,
      };
    } catch (error) {
      console.error('❌ forcePollAll error:', error.message);
      return { success: false, error: error.message };
    }
  }

  /** Alias untuk kompatibilitas (dipanggil dari socket 'request-refresh'). */
  async pollAllIoTDevices() {
    return this.forcePollAll();
  }

  async forceUpdateRoom(roomId) {
    try {
      const room = await Room.findById(roomId);
      if (!room) return { success: false, message: 'Room not found' };

      if (!room.iotDeviceId) {
        return { success: false, message: 'Room is not configured for IoT' };
      }

      const device = await IoTDevice.findById(room.iotDeviceId);
      if (!device) return { success: false, message: 'IoT device not found' };

      const result = await this.pullDevice(device, [room]);
      this._printBatch([result]);

      if (!result.success) {
        return { success: false, message: result.error };
      }
      return { success: true, data: result.iotData, deviceName: device.name };
    } catch (error) {
      console.log(BORDER_TOP);
      console.log(`❌ forceUpdateRoom(${roomId}) error: ${error.message}`);
      console.log(BORDER_BOTTOM);
      return { success: false, error: error.message };
    }
  }

  // ============================================================
  // LOGGING — cetak langsung per push (tanpa batching 1.2 detik)
  // ============================================================
  _printPushLog(r) {
    console.log(' ');
    console.log(`📥 Push received: ${r.deviceName} (${r.endpoint})`);
    console.log(BORDER_TOP);
    if (r.success) {
      const lines = r.roomLogs || [];
      if (lines.length === 0) {
        console.log(
          `ℹ️  Device ${r.deviceName}: no rooms updated (no rooms mapped or all demoMode)`
        );
      } else {
        lines.forEach((line) => console.log(line));
      }
    } else {
      console.log(`❌ Push error (${r.deviceName}): ${r.error || 'unknown error'}`);
    }
    console.log(BORDER_BOTTOM);
    console.log(`🕒 ${formatLogDateTime()}`);
    console.log(' ');
    console.log(`\n${SEPARATOR}\n`);
  }

  // Dipakai khusus untuk pull on-demand (forcePollAll / forceUpdateRoom)
  _printBatch(results) {
    const total = results.length;
    const successful = results.filter((r) => r.success).length;

    console.log(`🔄 Polling ${total} IoT devices...`);
    results.forEach((r) => {
      console.log(`📡 Polling device: ${r.deviceName} (${r.endpoint})`);
    });

    results.forEach((r) => {
      console.log(BORDER_TOP);
      if (r.success) {
        const lines = r.roomLogs || [];
        if (lines.length === 0) {
          console.log(
            `ℹ️  Device ${r.deviceName}: no rooms updated (no rooms mapped or all demoMode)`
          );
        } else {
          lines.forEach((line) => console.log(line));
        }
      } else {
        console.log(`❌ Error polling device ${r.deviceName}: ${r.error || 'unknown error'}`);
      }
      console.log(BORDER_BOTTOM);
    });

    console.log(`\n✅ IoT polling completed: ${successful}/${total} successful`);
    console.log(`🕒 Updated at ${formatLogDateTime()}`);
    console.log(`\n${SEPARATOR}\n`);
  }

  getStatus() {
    return {
      isRunning: this.isRunning,
      mode: 'push',
      lastUpdate: new Date(),
      socketConnected: this.io !== null,
      healthCheckIntervalMs: HEALTH_CHECK_INTERVAL_MS,
      isPolling: false,
      stats: { ...this.stats },
    };
  }
}

const iotService = new IoTService();
module.exports = iotService;