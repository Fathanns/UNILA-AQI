const express = require('express');
const router = express.Router();
const mongoose = require('mongoose');
const SensorData = require('../models/SensorData');
const Room = require('../models/Room');
const { optionalAdminMiddleware } = require('../middleware/authMiddleware');
const memoryCache = require('../utils/memoryCache');

// TTL cache singkat per endpoint grafik agar akses serentak tidak membebani MongoDB
const SENSOR_24H_TTL_MS = 15 * 1000;
const SENSOR_HISTORY_TODAY_TTL_MS = 20 * 1000;
const SENSOR_HISTORY_PAST_TTL_MS = 10 * 60 * 1000;
const SENSOR_MONTH_CURRENT_TTL_MS = 30 * 1000;
const SENSOR_MONTH_PAST_TTL_MS = 15 * 60 * 1000;

/**
 * Tolak akses riwayat sensor ruangan yang disembunyikan (`isVisibleOnDashboard: false`)
 * bagi pemanggil non-admin. Admin yang membawa JWT valid tetap diizinkan.
 */
async function requireRoomAccess(req, res, next) {
  try {
    const { roomId } = req.params;
    if (!mongoose.Types.ObjectId.isValid(roomId)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid room ID format',
      });
    }

    if (req.isAdmin) {
      return next();
    }

    const room = await Room.findById(roomId).select('isVisibleOnDashboard').lean();
    if (!room || room.isVisibleOnDashboard === false) {
      return res.status(404).json({
        success: false,
        message: 'Room not found',
      });
    }

    return next();
  } catch (error) {
    console.error('Error checking room access:', error);
    return res.status(500).json({
      success: false,
      message: 'Error verifying room access',
    });
  }
}

// Helper function untuk convert string ke ObjectId
const toObjectId = (id) => {
  try {
    return new mongoose.Types.ObjectId(id);
  } catch (error) {
    return null;
  }
};

// ============================================================
// Helper: Format tanggal WIB
// ============================================================
const WIB_OFFSET_MS = 7 * 60 * 60 * 1000;

/** Kembalikan tanggal hari ini (WIB) dalam format YYYY-MM-DD */
function getTodayWIBDateStr() {
  const now = new Date();
  const wib = new Date(now.getTime() + WIB_OFFSET_MS);
  return wib.toISOString().split('T')[0];
}

/** Format timestamp menjadi "HH:MM" dalam zona WIB */
function formatWIBTimeLabel(timestamp) {
  const wibDate = new Date(new Date(timestamp).getTime() + WIB_OFFSET_MS);
  const hh = wibDate.getUTCHours().toString().padStart(2, '0');
  const mm = wibDate.getUTCMinutes().toString().padStart(2, '0');
  return `${hh}:${mm}`;
}

// ============================================================
// GET sensor data for a room (24 jam terakhir)
// ============================================================
router.get('/:roomId', optionalAdminMiddleware, requireRoomAccess, async (req, res) => {
  try {
    const { roomId } = req.params;

    if (!mongoose.Types.ObjectId.isValid(roomId)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid room ID format'
      });
    }

    const payload = await memoryCache.getOrSet(
      `sensor:${roomId}:24h`,
      SENSOR_24H_TTL_MS,
      async () => {
        // Ambil data 24 jam terakhir
        const now = new Date();
        const dateFilter = { timestamp: { $gte: new Date(now - 24 * 60 * 60 * 1000) } };

        const sensorData = await SensorData.find({
          roomId: toObjectId(roomId),
          ...dateFilter,
        })
          .sort({ timestamp: 1 })
          .lean();

        return {
          success: true,
          data: sensorData,
          count: sensorData.length,
          message: '24 hours data loaded',
        };
      }
    );

    res.json(payload);
  } catch (error) {
    console.error('Error fetching sensor data:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching sensor data'
    });
  }
});

// ============================================================
// GET sensor data by date untuk grafik history (WIB aware)
// ============================================================
// FIXED (2026-11):
//   - Query rentang tanggal menggunakan zona WIB (+07:00)
//     sehingga pukul 00:00 WIB s/d 23:59 WIB terambil penuh.
//   - $hour & $minute diberi timezone "+07:00" agar label
//     chart menunjukkan jam WIB, bukan UTC.
//   - Fallback raw data juga diformat ke WIB (bukan UTC).
//   - ✅ BARU: timestamp hasil group di-rebuild via $dateFromParts
//     sehingga SELALU jatuh tepat di menit :00 atau :30 (detik = 0).
//     Ini mencegah label aneh seperti 16:46 di chart frontend.
//
// Pipeline:
//   1. $match      — filter roomId + rentang tanggal WIB
//   2. $addFields  — hitung slot interval (WIB)
//   3. $sort       — urutkan ascending (WAJIB untuk $first)
//   4. $group      — per (hour, interval), ambil $first
//   5. $sort       — urutkan hasil akhir kronologis
//   6. $project    — rebuild timestamp ke slot (detik = 0),
//                    format timeLabel "HH:MM" (WIB)
// ============================================================
router.get('/:roomId/history', optionalAdminMiddleware, requireRoomAccess, async (req, res) => {
  try {
    const { roomId } = req.params;
    const { date, interval = 30 } = req.query;

    if (!mongoose.Types.ObjectId.isValid(roomId)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid room ID format'
      });
    }

    // ✅ FIX: Waktu WIB (UTC+7)
    const todayWib = getTodayWIBDateStr();
    const effectiveDate = typeof date === 'string' && date.trim() ? date.trim() : todayWib;
    const startDate = new Date(`${effectiveDate}T00:00:00.000+07:00`);
    const endDate = new Date(`${effectiveDate}T23:59:59.999+07:00`);

    if (Number.isNaN(startDate.getTime()) || Number.isNaN(endDate.getTime())) {
      return res.status(400).json({
        success: false,
        message: 'Parameter date tidak valid (gunakan YYYY-MM-DD)',
      });
    }

    const intervalNum = parseInt(interval, 10);
    if (isNaN(intervalNum) || intervalNum <= 0) {
      return res.status(400).json({
        success: false,
        message: 'Parameter interval tidak valid',
      });
    }

    const cacheTtlMs =
      effectiveDate < todayWib ? SENSOR_HISTORY_PAST_TTL_MS : SENSOR_HISTORY_TODAY_TTL_MS;
    const cacheKey = `sensor:${roomId}:history:${effectiveDate}:${intervalNum}`;

    const payload = await memoryCache.getOrSet(cacheKey, cacheTtlMs, async () => {
      // Bucket nearest-neighbor (±interval/2, misal ±15 menit untuk interval 30 menit):
      // - Slot 16:00 mencakup 15:45:00 s/d 16:14:59 (diambil data terdekat ke 16:00)
      // - Slot 16:30 mencakup 16:15:00 s/d 16:44:59 (diambil data terdekat ke 16:30)
      // - Slot yang waktunya > jam sekarang tidak ditampilkan
      const intervalMs = intervalNum * 60 * 1000;
      const halfIntervalMs = Math.floor(intervalMs / 2);
      const startDateMs = startDate.getTime();
      const queryStartDate = new Date(startDateMs - halfIntervalMs);
      const now = new Date();
      const maxSlotDate = endDate < now ? endDate : now;

      console.log(
        `📊 Fetching history data for room ${roomId} from ${queryStartDate.toISOString()} to ${endDate.toISOString()} (interval: ±${intervalNum / 2}m, maxSlot: ${maxSlotDate.toISOString()})`
      );

      const aggregationPipeline = [
        {
          $match: {
            roomId: toObjectId(roomId),
            timestamp: { $gte: queryStartDate, $lte: endDate }
          }
        },
        {
          $addFields: {
            slotTimestamp: {
              $toDate: {
                $add: [
                  startDateMs,
                  {
                    $multiply: [
                      {
                        $floor: {
                          $divide: [
                            {
                              $add: [
                                { $subtract: [{ $toLong: '$timestamp' }, startDateMs] },
                                halfIntervalMs
                              ]
                            },
                            intervalMs
                          ]
                        }
                      },
                      intervalMs
                    ]
                  }
                ]
              }
            }
          }
        },
        {
          // Hanya tampilkan slot pada tanggal yang dipilih & waktunya <= jam sekarang
          $match: {
            slotTimestamp: { $gte: startDate, $lte: maxSlotDate }
          }
        },
        {
          // Hitung jarak absolut dari timestamp data ke waktu slot target
          $addFields: {
            distanceMs: {
              $abs: {
                $subtract: [{ $toLong: '$timestamp' }, { $toLong: '$slotTimestamp' }]
              }
            }
          }
        },
        {
          // Urutkan per slot berdasarkan jarak terdekat (jika seri, pilih yang lebih awal)
          $sort: { slotTimestamp: 1, distanceMs: 1, timestamp: 1 }
        },
        {
          $group: {
            _id: '$slotTimestamp',
            aqi: { $first: '$aqi' },
            pm25: { $first: '$pm25' },
            pm10: { $first: '$pm10' },
            co: { $first: '$co' },
            so2: { $first: '$so2' },
            o3: { $first: '$o3' },
            no2: { $first: '$no2' },
            temperature: { $first: '$temperature' },
            humidity: { $first: '$humidity' },
            category: { $first: '$category' }
          }
        },
        {
          $sort: { _id: 1 }
        },
        {
          $project: {
            _id: 0,
            timestamp: '$_id',
            hour: { $hour: { date: '$_id', timezone: '+07:00' } },
            interval: { $minute: { date: '$_id', timezone: '+07:00' } },
            timeLabel: {
              $dateToString: {
                date: '$_id',
                format: '%H:%M',
                timezone: '+07:00'
              }
            },
            aqi: 1,
            pm25: 1,
            pm10: 1,
            co: 1,
            so2: 1,
            o3: 1,
            no2: 1,
            temperature: 1,
            humidity: 1,
            category: 1
          }
        }
      ];

      const aggregatedData = await SensorData.aggregate(aggregationPipeline);

      return {
        success: true,
        data: aggregatedData,
        aggregated: true,
        count: aggregatedData.length,
        startDate,
        endDate,
        message: 'Aggregated history data loaded'
      };
    });

    res.json(payload);
  } catch (error) {
    console.error('Error fetching history data:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching history data'
    });
  }
});

// ============================================================
// GET monthly trend (WIB aware)
// ============================================================
router.get('/:roomId/monthly', optionalAdminMiddleware, requireRoomAccess, async (req, res) => {
  try {
    const { roomId } = req.params;
    const year  = parseInt(req.query.year, 10);
    const month = parseInt(req.query.month, 10);

    if (!mongoose.Types.ObjectId.isValid(roomId)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid room ID format',
      });
    }

    if (isNaN(year) || year < 2000 || year > 2100) {
      return res.status(400).json({
        success: false,
        message: 'Parameter year tidak valid',
      });
    }

    if (isNaN(month) || month < 1 || month > 12) {
      return res.status(400).json({
        success: false,
        message: 'Parameter month tidak valid (1-12)',
      });
    }

    const nowWib = new Date(Date.now() + WIB_OFFSET_MS);
    const currentYear = nowWib.getUTCFullYear();
    const currentMonth = nowWib.getUTCMonth() + 1;
    const isPastMonth =
      year < currentYear || (year === currentYear && month < currentMonth);
    const cacheTtlMs = isPastMonth
      ? SENSOR_MONTH_PAST_TTL_MS
      : SENSOR_MONTH_CURRENT_TTL_MS;
    const cacheKey = `sensor:${roomId}:monthly:${year}-${month}`;

    const payload = await memoryCache.getOrSet(cacheKey, cacheTtlMs, async () => {
      // ✅ FIX: gunakan zona WIB agar cut-off tanggal akurat
      const startOfMonth = new Date(
        `${year}-${String(month).padStart(2, '0')}-01T00:00:00.000+07:00`
      );
      // Hari terakhir bulan: tanggal 0 dari bulan berikutnya
      const lastDay = new Date(year, month, 0).getDate();
      const endOfMonth = new Date(
        `${year}-${String(month).padStart(2, '0')}-${String(lastDay).padStart(2, '0')}T23:59:59.999+07:00`
      );

      console.log(
        `📊 Monthly trend → room ${roomId} | ${year}-${String(month).padStart(2, '0')} | ` +
        `${startOfMonth.toISOString()} → ${endOfMonth.toISOString()}`
      );

      const allParams = [
        'aqi', 'pm25', 'pm10', 'co', 'so2', 'o3', 'no2',
        'temperature', 'humidity',
      ];

      // Accumulator 1 tahap langsung dari seluruh record mentah per hari-dalam-minggu
      const monthlyAcc = {
        distinctDays: {
          $addToSet: { $dayOfMonth: { date: '$timestamp', timezone: '+07:00' } },
        },
      };
      allParams.forEach((p) => {
        monthlyAcc[`max_${p}`] = { $max: `$${p}` };
        monthlyAcc[`avg_${p}`] = { $avg: `$${p}` };
        monthlyAcc[`min_${p}`] = { $min: `$${p}` };
      });

      const pipeline = [
        // 1. Filter: room + rentang bulan + BUKAN anomali + BUKAN error (-1)
        {
          $match: {
            roomId: toObjectId(roomId),
            timestamp: { $gte: startOfMonth, $lte: endOfMonth },
            isAnomaly: { $ne: true },
            aqi: { $gte: 0 },
          },
        },
        // 2. Hitung index hari dalam minggu (Senin=1 .. Minggu=7) — WIB
        {
          $addFields: {
            dayOfWeekMonSun: {
              $add: [
                {
                  $mod: [
                    {
                      $add: [
                        { $dayOfWeek: { date: '$timestamp', timezone: '+07:00' } },
                        5,
                      ],
                    },
                    7,
                  ],
                },
                1,
              ],
            },
          },
        },
        // 3. Group langsung per hari-dalam-minggu dari seluruh record mentah
        {
          $group: {
            _id: '$dayOfWeekMonSun',
            ...monthlyAcc,
          },
        },
        // 4. Urutkan Senin..Minggu
        { $sort: { _id: 1 } },
      ];

      const rawResult = await SensorData.aggregate(pipeline);

      const dayNames = [
        'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu',
      ];

      const rawNum = (v) =>
        typeof v === 'number' && Number.isFinite(v) ? v : null;

      const round2 = (v) =>
        typeof v === 'number' && Number.isFinite(v)
          ? Math.round(v * 100) / 100
          : null;

      const days = [];
      for (let i = 1; i <= 7; i++) {
        const found = rawResult.find((r) => r._id === i);

        const values = {};
        allParams.forEach((p) => {
          values[p] = {
            max: found ? rawNum(found[`max_${p}`]) : null,
            avg: found ? round2(found[`avg_${p}`]) : null,
            min: found ? rawNum(found[`min_${p}`]) : null,
          };
        });

        const hasData = values.aqi.max !== null;

        days.push({
          day: i,
          dayName: dayNames[i - 1],
          hasData,
          weekCount: found?.distinctDays?.length ?? 0,
          values,
        });
      }

      return {
        success: true,
        year,
        month,
        roomId,
        startDate: startOfMonth,
        endDate: endOfMonth,
        days,
        message: 'Monthly trend data loaded',
      };
    });

    res.json(payload);
  } catch (error) {
    console.error('Error fetching monthly trend:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching monthly trend'
    });
  }
});

// ============================================================
// GET daily history per tanggal kalender dalam bulan (WIB aware)
// ============================================================
router.get('/:roomId/daily', optionalAdminMiddleware, requireRoomAccess, async (req, res) => {
  try {
    const { roomId } = req.params;
    const year  = parseInt(req.query.year, 10);
    const month = parseInt(req.query.month, 10);

    if (!mongoose.Types.ObjectId.isValid(roomId)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid room ID format',
      });
    }

    if (isNaN(year) || year < 2000 || year > 2100) {
      return res.status(400).json({
        success: false,
        message: 'Parameter year tidak valid',
      });
    }

    if (isNaN(month) || month < 1 || month > 12) {
      return res.status(400).json({
        success: false,
        message: 'Parameter month tidak valid (1-12)',
      });
    }

    // Tentukan batas hari terakhir yang ditampilkan (zona WIB)
    const nowWib = new Date(Date.now() + WIB_OFFSET_MS);
    const currentYear = nowWib.getUTCFullYear();
    const currentMonth = nowWib.getUTCMonth() + 1;
    const currentDay = nowWib.getUTCDate();

    const lastDayOfMonth = new Date(Date.UTC(year, month, 0)).getUTCDate();
    let maxDay;
    if (year > currentYear || (year === currentYear && month > currentMonth)) {
      maxDay = 0;
    } else if (year === currentYear && month === currentMonth) {
      maxDay = currentDay;
    } else {
      maxDay = lastDayOfMonth;
    }

    const monthPadded = String(month).padStart(2, '0');
    const startOfMonth = new Date(`${year}-${monthPadded}-01T00:00:00.000+07:00`);
    const endDay = maxDay > 0 ? maxDay : lastDayOfMonth;
    const endOfRange = new Date(
      `${year}-${monthPadded}-${String(endDay).padStart(2, '0')}T23:59:59.999+07:00`
    );

    if (maxDay === 0) {
      return res.json({
        success: true,
        year,
        month,
        roomId,
        startDate: startOfMonth,
        endDate: endOfRange,
        days: [],
        message: 'Daily history data loaded',
      });
    }

    const isPastMonth =
      year < currentYear || (year === currentYear && month < currentMonth);
    const cacheTtlMs = isPastMonth
      ? SENSOR_MONTH_PAST_TTL_MS
      : SENSOR_MONTH_CURRENT_TTL_MS;
    const cacheKey = `sensor:${roomId}:daily:${year}-${month}:${maxDay}`;

    const payload = await memoryCache.getOrSet(cacheKey, cacheTtlMs, async () => {
      console.log(
        `📊 Daily history → room ${roomId} | ${year}-${monthPadded} (1..${maxDay}) | ` +
        `${startOfMonth.toISOString()} → ${endOfRange.toISOString()}`
      );

      const allParams = [
        'aqi', 'pm25', 'pm10', 'co', 'so2', 'o3', 'no2',
        'temperature', 'humidity',
      ];

      const dailyAcc = { count: { $sum: 1 } };
      allParams.forEach((p) => {
        dailyAcc[`max_${p}`] = { $max: `$${p}` };
        dailyAcc[`avg_${p}`] = { $avg: `$${p}` };
        dailyAcc[`min_${p}`] = { $min: `$${p}` };
      });

      const pipeline = [
        // 1. Filter: room + rentang tanggal + BUKAN anomali + BUKAN error (-1)
        {
          $match: {
            roomId: toObjectId(roomId),
            timestamp: { $gte: startOfMonth, $lte: endOfRange },
            isAnomaly: { $ne: true },
            aqi: { $gte: 0 },
          },
        },
        // 2. Group per tanggal kalender (WIB)
        {
          $group: {
            _id: { $dayOfMonth: { date: '$timestamp', timezone: '+07:00' } },
            ...dailyAcc,
          },
        },
        // 3. Urutkan dari tanggal 1 ke tanggal terbaru
        { $sort: { _id: 1 } },
      ];

      const rawResult = await SensorData.aggregate(pipeline);
      const resultByDate = new Map(rawResult.map((r) => [r._id, r]));

      const dayNames = [
        'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu',
      ];
      const shortDayNames = [
        'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min',
      ];

      const rawNum = (v) =>
        typeof v === 'number' && Number.isFinite(v) ? v : null;

      const round2 = (v) =>
        typeof v === 'number' && Number.isFinite(v)
          ? Math.round(v * 100) / 100
          : null;

      const days = [];
      for (let d = 1; d <= maxDay; d++) {
        const found = resultByDate.get(d);
        const jsDow = new Date(Date.UTC(year, month - 1, d)).getUTCDay(); // 0=Min..6=Sab
        const dowMonSun = jsDow === 0 ? 7 : jsDow; // 1=Sen..7=Min
        const dd = String(d).padStart(2, '0');

        const values = {};
        allParams.forEach((p) => {
          values[p] = {
            max: found ? rawNum(found[`max_${p}`]) : null,
            avg: found ? round2(found[`avg_${p}`]) : null,
            min: found ? rawNum(found[`min_${p}`]) : null,
          };
        });

        const hasData = allParams.some((p) => values[p].max !== null);

        days.push({
          date: d,
          dateStr: `${year}-${monthPadded}-${dd}`,
          dayOfWeek: dowMonSun,
          dayName: dayNames[dowMonSun - 1],
          label: `${shortDayNames[dowMonSun - 1]}, ${dd}`,
          hasData,
          count: found?.count ?? 0,
          values,
        });
      }

      return {
        success: true,
        year,
        month,
        roomId,
        startDate: startOfMonth,
        endDate: endOfRange,
        days,
        message: 'Daily history data loaded',
      };
    });

    res.json(payload);
  } catch (error) {
    console.error('Error fetching daily history:', error);
    res.status(500).json({
      success: false,
      message: 'Error fetching daily history'
    });
  }
});

module.exports = router;