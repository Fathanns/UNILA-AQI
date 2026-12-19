const http = require('http');
const crypto = require('crypto');

// ============================================================
// KONFIGURASI SIMULATOR STANDALONE — SIMULATOR SANGAT TIDAK SEHAT
// ============================================================
const DEVICE_ID = 'sangattidaksehat';
const ROOM_NAME = 'Simulator Sangat Tidak Sehat';
const CATEGORY_KEY = 'sangat_tidak_sehat';
const CATEGORY_LABEL = 'Sangat Tidak Sehat (ISPU 201-300)';
const DEFAULT_PORT = 3009;
const PORT = Number(process.env.PORT || process.env.IOT_PORT || DEFAULT_PORT);
const HOST = '0.0.0.0';

const GENERATE_INTERVAL_MS = 1000; // Generate data setiap 1 detik
const PUSH_INTERVAL_MS = 5000;     // Cek & push ke backend setiap 5 detik
const PUSH_TIMEOUT_MS = 8000;
const FREEZE_PROBABILITY = 0.05;   // 5% peluang data tidak di-generate (freeze) pada siklus 5 detik

// Rentang konsentrasi polutan (µg/m³) sesuai breakpoint Permen LHK No. P.14/2020
// Batas bawah dibuat ketat di atas ambang bawah segmen agar kategori ISPU tidak turun.
const POLLUTANT_RANGES = {
  pm25: [150.5, 250.4],
  pm10: [351, 420],
  co:   [15001, 30000],
  so2:  [401, 800],
  o3:   [401, 800],
  no2:  [1131, 2260],
};

// Sisi rentang suhu & kelembaban yang dipilih acak pada setiap siklus generate (1 detik)
const TEMP_MODES = ['dingin', 'panas'];
const HUM_MODES = ['kurang_lembab', 'lembab'];

const INGEST_URL = process.env.INGEST_URL || '';
const INGEST_SECRET = process.env.INGEST_SECRET || '';
// Kunci autentikasi endpoint simulator (X-API-Key).
// Memakai IOT_API_KEY bila diset, atau fallback ke INGEST_SECRET agar selaras dengan backend.
const API_KEY = (process.env.IOT_API_KEY || INGEST_SECRET || '').trim();

const RAW_CORS_ORIGIN = (process.env.SIMULATOR_CORS_ORIGIN || '').trim();
const ALLOWED_ORIGINS =
  RAW_CORS_ORIGIN && RAW_CORS_ORIGIN !== '*'
    ? new Set(RAW_CORS_ORIGIN.split(',').map((o) => o.trim()).filter(Boolean))
    : null;

const MAX_BODY_BYTES = 16 * 1024; // 16 KB
const RATE_LIMIT_WINDOW_MS = 60 * 1000; // 1 menit
const RATE_LIMIT_PUBLIC_MAX = Number(process.env.SIMULATOR_RATE_LIMIT_MAX || 60);
const RATE_LIMIT_AUTH_MAX = Number(process.env.SIMULATOR_AUTH_RATE_LIMIT_MAX || 180);
const RATE_LIMIT_MAX_ENTRIES = 5000;

const DAY_NAMES = ['Minggu', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu'];
const SENSOR_KEYS = ['pm25', 'pm10', 'co', 'so2', 'o3', 'no2', 'temperature', 'humidity'];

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

function pickRandom(list) {
  return list[Math.floor(Math.random() * list.length)];
}

// ============================================================
// STATE SIMULATOR (KATEGORI TETAP, TANPA CSV)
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
    mode: 'fixed',
    type: CATEGORY_KEY,
    tempLock: null,
    humLock: null,
    remainingSec: null,
    ticksSinceCheck: 0,
  },
};

// ============================================================
// GENERATOR DATA SENSOR (TANPA FIELD AQI)
// ============================================================
function generateTemperature(mode) {
  switch (mode) {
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

function generateHumidity(mode) {
  switch (mode) {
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
  const tempMode = pickRandom(TEMP_MODES);
  const humMode = pickRandom(HUM_MODES);

  state.anomaly.tempLock = tempMode;
  state.anomaly.humLock = humMode;

  return {
    pm25: randFloat(POLLUTANT_RANGES.pm25[0], POLLUTANT_RANGES.pm25[1], 2),
    pm10: randFloat(POLLUTANT_RANGES.pm10[0], POLLUTANT_RANGES.pm10[1], 2),
    co: randFloat(POLLUTANT_RANGES.co[0], POLLUTANT_RANGES.co[1], 2),
    so2: randFloat(POLLUTANT_RANGES.so2[0], POLLUTANT_RANGES.so2[1], 2),
    o3: randFloat(POLLUTANT_RANGES.o3[0], POLLUTANT_RANGES.o3[1], 2),
    no2: randFloat(POLLUTANT_RANGES.no2[0], POLLUTANT_RANGES.no2[1], 2),
    temperature: generateTemperature(tempMode),
    humidity: generateHumidity(humMode),
    isAnomaly: true,
    anomalyType: CATEGORY_KEY,
    timestamp: now.toISOString(),
    wibDay: wib.dayName,
    wibSlot: wib.slotLabel,
  };
}

function tickGenerate() {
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
          `📤 [${DEVICE_ID}] PUSH → HTTP ${res.status} (${elapsed} ms) PM2.5=${snapshot.pm25} PM10=${snapshot.pm10} CO=${snapshot.co} SO2=${snapshot.so2} O3=${snapshot.o3} NO2=${snapshot.no2} Suhu=${snapshot.temperature}°C RH=${snapshot.humidity}% [${CATEGORY_KEY}]`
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
// KEAMANAN HTTP (AUTH X-API-KEY, CORS TERBATAS, RATE LIMIT)
// ============================================================
function verifyApiKey(req) {
  if (!API_KEY) return false;
  const raw = req.headers['x-api-key'];
  if (typeof raw !== 'string') return false;
  const provided = raw.trim();
  if (!provided) return false;

  const a = Buffer.from(provided, 'utf8');
  const b = Buffer.from(API_KEY, 'utf8');
  if (a.length !== b.length) return false;
  return crypto.timingSafeEqual(a, b);
}

function isTrustedLocalProxy(remoteAddress) {
  const addr = String(remoteAddress || '').trim();
  return (
    addr === '127.0.0.1' ||
    addr === '::1' ||
    addr === '::ffff:127.0.0.1'
  );
}

function getClientIp(req) {
  const remote = req.socket?.remoteAddress || 'unknown';
  // Hanya percaya header proxy (Cloudflare Tunnel) bila koneksi TCP berasal dari loopback lokal.
  if (isTrustedLocalProxy(remote)) {
    const cfIp = req.headers['cf-connecting-ip'];
    if (typeof cfIp === 'string' && cfIp.trim()) {
      return cfIp.trim();
    }
    const xff = req.headers['x-forwarded-for'];
    if (typeof xff === 'string' && xff.trim()) {
      return xff.split(',')[0].trim();
    }
  }
  return remote;
}

const rateLimitStore = new Map();

function checkRateLimit(clientIp, isAuthenticated) {
  const now = Date.now();
  const limit = isAuthenticated ? RATE_LIMIT_AUTH_MAX : RATE_LIMIT_PUBLIC_MAX;
  const bucketKey = `${isAuthenticated ? 'auth' : 'pub'}:${clientIp}`;
  let entry = rateLimitStore.get(bucketKey);

  if (!entry || now >= entry.resetAt) {
    // Batasi ukuran Map agar memori tetap aman di bawah batas PM2 (150M).
    if (!entry && rateLimitStore.size >= RATE_LIMIT_MAX_ENTRIES) {
      for (const [k, v] of rateLimitStore.entries()) {
        if (now >= v.resetAt) rateLimitStore.delete(k);
        if (rateLimitStore.size < RATE_LIMIT_MAX_ENTRIES) break;
      }
      if (rateLimitStore.size >= RATE_LIMIT_MAX_ENTRIES) {
        const oldestKey = rateLimitStore.keys().next().value;
        if (oldestKey !== undefined) rateLimitStore.delete(oldestKey);
      }
    }
    entry = { count: 1, resetAt: now + RATE_LIMIT_WINDOW_MS };
    rateLimitStore.set(bucketKey, entry);
    return { allowed: true, retryAfterSec: 0 };
  }

  entry.count += 1;
  if (entry.count > limit) {
    const retryAfterSec = Math.max(1, Math.ceil((entry.resetAt - now) / 1000));
    return { allowed: false, retryAfterSec };
  }
  return { allowed: true, retryAfterSec: 0 };
}

setInterval(() => {
  const now = Date.now();
  for (const [key, entry] of rateLimitStore.entries()) {
    if (now >= entry.resetAt) {
      rateLimitStore.delete(key);
    }
  }
}, RATE_LIMIT_WINDOW_MS).unref();

function buildBaseHeaders(req, extraHeaders = {}) {
  const headers = {
    'X-Content-Type-Options': 'nosniff',
    'Cache-Control': 'no-store',
    'X-Frame-Options': 'DENY',
    'Referrer-Policy': 'no-referrer',
    ...extraHeaders,
  };

  // Tidak membuka Access-Control-Allow-Origin: * secara default (akses server-to-server).
  const origin = typeof req.headers.origin === 'string' ? req.headers.origin.trim() : '';
  if (origin && ALLOWED_ORIGINS && ALLOWED_ORIGINS.has(origin)) {
    headers['Access-Control-Allow-Origin'] = origin;
    headers['Vary'] = 'Origin';
    headers['Access-Control-Allow-Methods'] = 'GET, POST, HEAD, OPTIONS';
    headers['Access-Control-Allow-Headers'] = 'Content-Type, X-API-Key';
  }

  return headers;
}

function sendJson(req, res, statusCode, data, extraHeaders = {}) {
  if (res.headersSent || res.writableEnded) return;
  const payload = JSON.stringify(data);
  const headers = buildBaseHeaders(req, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(payload, 'utf8'),
    ...extraHeaders,
  });
  res.writeHead(statusCode, headers);
  res.end(req.method === 'HEAD' ? undefined : payload);
}

// ============================================================
// HTTP SERVER STANDALONE (1 KATEGORI = 1 ENDPOINT)
// ============================================================
const server = http.createServer((req, res) => {
  let parsedUrl;
  try {
    parsedUrl = new URL(req.url || '/', 'http://localhost');
  } catch (_) {
    return sendJson(req, res, 400, {
      success: false,
      message: 'Bad request',
    });
  }

  const pathname = parsedUrl.pathname;
  const normalizedPath = pathname.toLowerCase();
  const method = req.method || 'GET';
  const wib = getWIBTimeInfo();
  const isAuthorized = verifyApiKey(req);
  const clientIp = getClientIp(req);

  const rate = checkRateLimit(clientIp, isAuthorized);
  if (!rate.allowed) {
    return sendJson(
      req,
      res,
      429,
      { success: false, message: 'Too many requests' },
      { 'Retry-After': String(rate.retryAfterSec) }
    );
  }

  console.log(`[${wib.timeLabel}] ${method} ${pathname}${isAuthorized ? ' [auth]' : ''}`);

  if (method === 'OPTIONS') {
    const origin = typeof req.headers.origin === 'string' ? req.headers.origin.trim() : '';
    if (origin && (!ALLOWED_ORIGINS || !ALLOWED_ORIGINS.has(origin))) {
      return sendJson(req, res, 403, {
        success: false,
        message: 'Origin tidak diizinkan',
      });
    }
    res.writeHead(204, buildBaseHeaders(req));
    res.end();
    return;
  }

  let bodyBytes = 0;
  let bodyTooLarge = false;

  req.on('error', () => {
    if (!res.headersSent && !res.writableEnded) {
      res.writeHead(400, buildBaseHeaders(req));
      res.end();
    }
  });

  req.on('data', (chunk) => {
    if (bodyTooLarge) return;
    bodyBytes += chunk.length;
    if (bodyBytes > MAX_BODY_BYTES) {
      bodyTooLarge = true;
      sendJson(req, res, 413, {
        success: false,
        message: 'Payload too large',
      });
      req.destroy();
    }
  });

  req.on('end', () => {
    if (bodyTooLarge || res.headersSent || res.writableEnded) return;

    try {
      // GET/HEAD /health — respons minimal agar tidak membocorkan detail internal
      if (normalizedPath === '/health' && (method === 'GET' || method === 'HEAD')) {
        return sendJson(req, res, 200, {
          status: 'ok',
          deviceId: DEVICE_ID,
        });
      }

      // GET /data/<DEVICE_ID> (wajib header X-API-Key, case-insensitive pada path)
      if (normalizedPath === `/data/${DEVICE_ID}` && method === 'GET') {
        if (!isAuthorized) {
          return sendJson(req, res, 401, {
            success: false,
            message: 'Unauthorized',
          });
        }

        if (!state.currentData) {
          state.currentData = generateSensorReading();
          state.lastGeneratedAt = state.currentData.timestamp;
        }

        const hasFields = parsedUrl.searchParams.has('fields');
        const hasExclude = parsedUrl.searchParams.has('exclude');
        const fieldsQuery = hasFields ? parsedUrl.searchParams.getAll('fields').join(',') : undefined;
        const excludeQuery = hasExclude ? parsedUrl.searchParams.getAll('exclude').join(',') : undefined;

        const sensorData = (hasFields || hasExclude)
          ? filterSensorData(state.currentData, fieldsQuery, excludeQuery)
          : { ...state.currentData };

        return sendJson(req, res, 200, {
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
            category: CATEGORY_KEY,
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

      // GET /status atau /status/<DEVICE_ID> (wajib header X-API-Key)
      if ((normalizedPath === '/status' || normalizedPath === `/status/${DEVICE_ID}`) && method === 'GET') {
        if (!isAuthorized) {
          return sendJson(req, res, 401, {
            success: false,
            message: 'Unauthorized',
          });
        }

        const totalCycles = state.pushCount + state.skipCount;
        return sendJson(req, res, 200, {
          success: true,
          deviceId: DEVICE_ID,
          roomName: ROOM_NAME,
          category: CATEGORY_KEY,
          endpoint: `/data/${DEVICE_ID}`,
          currentTimeWIB: `${wib.dayName}, ${wib.timeLabel}`,
          currentSlotWIB: wib.slotLabel,
          isFrozen: state.isFrozen,
          anomaly: state.anomaly,
          lastGeneratedAt: state.lastGeneratedAt,
          pushStats: {
            pushEnabled: Boolean(INGEST_URL && INGEST_SECRET),
            pushCount: state.pushCount,
            skipCount: state.skipCount,
            freezeCount: state.freezeCount,
            pushRate: totalCycles > 0 ? `${((state.pushCount / totalCycles) * 100).toFixed(1)}%` : '0%',
          },
          currentData: state.currentData,
        });
      }

      // POST /force-update atau /force-update/<DEVICE_ID> (wajib header X-API-Key)
      if ((normalizedPath === '/force-update' || normalizedPath === `/force-update/${DEVICE_ID}`) && method === 'POST') {
        if (!isAuthorized) {
          return sendJson(req, res, 401, {
            success: false,
            message: 'Unauthorized',
          });
        }

        state.isFrozen = false;
        state.lastPushedData = null;
        state.currentData = generateSensorReading();
        state.lastGeneratedAt = state.currentData.timestamp;
        console.log(`🔄 [${DEVICE_ID}] Force update dipicu`);
        return sendJson(req, res, 200, {
          success: true,
          message: 'Force update berhasil dijalankan',
          deviceId: DEVICE_ID,
          data: state.currentData,
        });
      }

      return sendJson(req, res, 404, {
        success: false,
        message: 'Endpoint tidak ditemukan',
      });
    } catch (error) {
      console.error(`❌ [${DEVICE_ID}] Server error:`, error);
      return sendJson(req, res, 500, {
        success: false,
        message: 'Internal server error',
      });
    }
  });
});

server.headersTimeout = 10000;
server.requestTimeout = 15000;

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
  console.log(`🎯 Kategori : ${CATEGORY_LABEL}`);
  console.log(`🌡️  Suhu     : ${TEMP_MODES.join(' / ')} (acak tiap 1 detik)`);
  console.log(`💧 Lembab   : ${HUM_MODES.join(' / ')} (acak tiap 1 detik)`);
  console.log(`📡 Endpoint : http://${HOST}:${PORT}/data/${DEVICE_ID}`);
  console.log(`📡 Health   : http://${HOST}:${PORT}/health`);
  console.log(`🕒 Waktu WIB: ${wib.dayName}, ${wib.timeLabel} (slot ${wib.slotLabel})`);
  console.log(`⚙️  Generate : setiap 1 detik | Push: setiap 5 detik (hanya jika berubah, 5% freeze)`);
  if (API_KEY) {
    console.log(`🔒 Proteksi X-API-Key AKTIF (rate limit: ${RATE_LIMIT_PUBLIC_MAX}/mnt publik, ${RATE_LIMIT_AUTH_MAX}/mnt auth)`);
  } else {
    console.log('⚠️  IOT_API_KEY / INGEST_SECRET belum diset — endpoint terproteksi akan membalas 401');
  }
  if (INGEST_URL && INGEST_SECRET) {
    console.log(`📤 Push aktif → ${INGEST_URL}`);
  } else {
    console.log('⚠️  Push ke backend NONAKTIF — set INGEST_URL dan INGEST_SECRET untuk mengaktifkan');
  }
});