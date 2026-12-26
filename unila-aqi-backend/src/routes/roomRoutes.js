const express = require('express');
const mongoose = require('mongoose');
const router = express.Router();
const Room = require('../models/Room');
const Building = require('../models/Building');
const SensorData = require('../models/SensorData');
const IoTDevice = require('../models/IoTDevice');
const { formatLastEdited, isSuperAdminReq } = require('../utils/editAudit');
const memoryCache = require('../utils/memoryCache');
const {
  buildRoomSnapshot,
  ensureInitialHistory,
  recordChangeHistory,
  getFormattedChangeHistory,
  deleteEntityChangeHistory,
} = require('../utils/changeHistory');
const {
  authMiddleware,
  adminMiddleware,
  optionalAdminMiddleware,
} = require('../middleware/authMiddleware');

const getRoomVisibilityFilter = (isAdmin) =>
  isAdmin ? {} : { isVisibleOnDashboard: { $ne: false } };
const notificationService = require('../services/notificationService');
const {
  getAQICategory,
  aqiToPm25,
  aqiToSO2,
  aqiToO3,
  aqiToNO2,
} = require('../utils/aqiCalculator');

// ============================================================
// Helper: resolve NAMA device IoT dari room.iotDeviceId
// ============================================================
// Catatan: `iotDeviceId` pada Room disimpan sebagai String (bukan ObjectId),
// jadi `populate()` tidak bisa dipakai — kita resolve manual lewat map.
// Hasil (null) berarti ruangan belum dikaitkan dengan device apapun.
async function resolveDeviceName(deviceId) {
  if (!deviceId) return null;
  try {
    const device = await IoTDevice.findById(deviceId).select('name').lean();
    return device?.name ?? null;
  } catch (_) {
    return null;
  }
}

/** Tambahkan field `iotDeviceName` ke object room (non-destructive). */
function withDeviceName(roomObj, deviceNameById) {
  const deviceId = roomObj.iotDeviceId ? roomObj.iotDeviceId.toString() : null;
  roomObj.iotDeviceName = deviceId ? deviceNameById.get(deviceId) ?? null : null;
  return roomObj;
}

const broadcastRoomUpdate = async (
  io,
  room,
  action,
  oldData = null,
  preResolvedDeviceName = undefined
) => {
  if (io) {
    // ✅ Sertakan nama device agar UI bisa langsung menampilkan nama,
    // bukan menunggu reload (hindari query duplikat jika sudah di-resolve).
    const iotDeviceName =
      preResolvedDeviceName !== undefined
        ? preResolvedDeviceName
        : await resolveDeviceName(room.iotDeviceId);

    const adminFormatted = formatLastEdited(room, { includeAdminId: false });
    const superAdminFormatted = formatLastEdited(room, { includeAdminId: true });

    const baseRoomPayload = {
      id: room._id,
      name: room.name,
      buildingId: room.building,
      buildingName: room.buildingName,
      iotDeviceId: room.iotDeviceId,
      iotDeviceName: iotDeviceName,
      isVisibleOnDashboard: room.isVisibleOnDashboard !== false,
      currentAQI: room.currentAQI,
      currentData: room.currentData,
      createdAt: room.createdAt,
      updatedAt: room.updatedAt
    };

    const nowTs = new Date();
    const updateData = {
      action: action,
      room: baseRoomPayload,
      oldData: oldData,
      timestamp: nowTs
    };
    const adminUpdateData = {
      action: action,
      room: {
        ...baseRoomPayload,
        lastEditedAt: room.lastEditedAt || null,
        lastEditedBy: adminFormatted.lastEditedBy || null,
      },
      oldData: oldData,
      timestamp: nowTs
    };
    const superAdminUpdateData = {
      action: action,
      room: {
        ...baseRoomPayload,
        lastEditedAt: room.lastEditedAt || null,
        lastEditedBy: superAdminFormatted.lastEditedBy || null,
      },
      oldData: oldData,
      timestamp: nowTs
    };

    const isVisible = room.isVisibleOnDashboard !== false;
    const roomIdStr = room._id.toString();

    if (isVisible) {
      io.to(roomIdStr).except('admins').emit('room-updated', updateData);
      io.except('admins').emit('dashboard-room-updated', updateData);

      io.to('admins').except('super_admins').emit('room-updated', adminUpdateData);
      io.to('admins').except('super_admins').emit('dashboard-room-updated', adminUpdateData);

      io.to('super_admins').emit('room-updated', superAdminUpdateData);
      io.to('super_admins').emit('dashboard-room-updated', superAdminUpdateData);
    } else {
      // Data lengkap ruangan tersembunyi hanya dikirim ke socket admin terverifikasi.
      io.to('admins').except('super_admins').emit('room-updated', adminUpdateData);
      io.to('admins').except('super_admins').emit('dashboard-room-updated', adminUpdateData);

      io.to('super_admins').emit('room-updated', superAdminUpdateData);
      io.to('super_admins').emit('dashboard-room-updated', superAdminUpdateData);

      // Saat ruangan baru saja disembunyikan, kirim sinyal minimal tanpa angka sensor
      // agar dashboard pengunjung langsung menyembunyikan kartu & melepas topik FCM.
      if (action === 'visibility-updated') {
        const hiddenNotice = {
          action: 'visibility-updated',
          room: {
            id: room._id,
            isVisibleOnDashboard: false,
          },
          timestamp: updateData.timestamp,
        };
        io.to(roomIdStr).except('admins').emit('room-updated', hiddenNotice);
        io.except('admins').emit('dashboard-room-updated', hiddenNotice);
      }
    }

    if (oldData) {
      const targetIo = isVisible ? io : io.to('admins');
      const targetRoomIo = isVisible ? io.to(roomIdStr) : io.to('admins');

      if (oldData.name !== room.name) {
        console.log(`🔄 Broadcasting room name change: ${oldData.name} -> ${room.name}`);

        targetIo.emit('room-name-changed', {
          roomId: room._id,
          oldName: oldData.name,
          newName: room.name,
          buildingName: room.buildingName,
          timestamp: new Date()
        });

        targetRoomIo.emit('room-name-updated', {
          roomId: room._id,
          oldName: oldData.name,
          newName: room.name,
          buildingName: room.buildingName,
          timestamp: new Date()
        });
      }

      if (oldData.buildingId !== room.building.toString()) {
        targetIo.emit('room-building-changed', {
          roomId: room._id,
          oldBuildingId: oldData.buildingId,
          newBuildingId: room.building,
          oldBuildingName: oldData.buildingName,
          newBuildingName: room.buildingName,
          timestamp: new Date()
        });
      }
    }

    console.log(`📢 Broadcast room ${action}: ${room.name} (${room._id})`);
  }
};

const ROOMS_PUBLIC_CACHE_KEY = 'rooms:public';
const ROOMS_PUBLIC_TTL_MS = 5000;

async function fetchRoomsList({ isAdmin, includeAdminId }) {
  const [rooms, devices] = await Promise.all([
    Room.find(getRoomVisibilityFilter(isAdmin))
      .populate('building', 'name code')
      .populate('lastEditedBy', 'name username adminId')
      .sort({ name: 1 })
      .lean(),
    IoTDevice.find({}, 'name').lean(),
  ]);

  const deviceNameById = new Map(
    devices.map((device) => [device._id.toString(), device.name])
  );

  return rooms.map((room) =>
    withDeviceName(formatLastEdited(room, { includeAdminId }), deviceNameById)
  );
}

// GET all rooms
// ✅ FIXED: sertakan `iotDeviceName` agar halaman Kelola Ruangan bisa
// menampilkan NAMA device yang dikaitkan (bukan label generik "Device IoT").
// Publik dicache singkat (5 detik) + .lean() agar lonjakan akses serentak dijawab dari RAM.
router.get('/', optionalAdminMiddleware, async (req, res) => {
  try {
    const includeAdminId = isSuperAdminReq(req);
    const data = req.isAdmin
      ? await fetchRoomsList({ isAdmin: true, includeAdminId })
      : await memoryCache.getOrSet(ROOMS_PUBLIC_CACHE_KEY, ROOMS_PUBLIC_TTL_MS, () =>
          fetchRoomsList({ isAdmin: false, includeAdminId: false })
        );

    res.json({
      success: true,
      count: data.length,
      data
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Error fetching rooms'
    });
  }
});

// ============================================================
// DEMO ENDPOINTS — untuk sidang/demo agar dosen bisa melihat
// semua kategori AQI (termasuk "Tidak Sehat" s/d "Berbahaya")
// secara deterministik tanpa menunggu random.
// ============================================================

// POST /demo-cycle — set beberapa ruangan ke kategori berbeda sekaligus.
// Berguna untuk menunjukkan semua warna AQI dalam 1 dashboard.
router.post('/demo-cycle', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const targets = [
      { aqi: 25,  label: 'Baik' },
      { aqi: 75,  label: 'Sedang' },
      { aqi: 150, label: 'Tidak Sehat' },
      { aqi: 250, label: 'Sangat Tidak Sehat' },
      { aqi: 400, label: 'Berbahaya' },
    ];

    const rooms = await Room.find().sort({ name: 1 }).limit(targets.length);

    if (rooms.length === 0) {
      return res.status(400).json({
        success: false,
        message: 'Belum ada ruangan. Tambahkan ruangan terlebih dahulu.'
      });
    }

    const io = req.app.get('socketio');
    const results = [];

    for (let i = 0; i < rooms.length && i < targets.length; i++) {
      const target = targets[i];
      const room = rooms[i];

      const pm25 = aqiToPm25(target.aqi);
      const pm10 = Math.round(pm25 * 1.5);
      const co = target.aqi > 200 ? 20000 : (target.aqi > 100 ? 12000 : 2000);
      const so2 = aqiToSO2(target.aqi);
      const o3 = aqiToO3(target.aqi);
      const no2 = aqiToNO2(target.aqi);
      const temperature = target.aqi > 200 ? 33 : (target.aqi > 100 ? 30 : 26);
      const humidity = target.aqi > 200 ? 80 : (target.aqi > 100 ? 70 : 55);

      room.demoMode = true;
      room.currentAQI = target.aqi;
      room.currentData = {
        pm25, pm10, co, so2, o3, no2,
        temperature, humidity,
        updatedAt: new Date()
      };
      room.updatedAt = new Date();
      await room.save();

      await new SensorData({
        roomId: room._id,
        roomName: room.name,
        buildingName: room.buildingName,
        aqi: target.aqi,
        pm25, pm10, co, so2, o3, no2,
        temperature, humidity,
        category: getAQICategory(target.aqi).category,
        timestamp: new Date(),
      }).save();

      if (io) {
        const targetIo = room.isVisibleOnDashboard === false ? io.to('admins') : io;
        targetIo.emit('dashboard-update', {
          type: 'room-data-updated',
          roomId: room._id,
          aqi: target.aqi,
          building: room.buildingName,
          timestamp: new Date()
        });
      }

      notificationService
        .evaluateAndNotify(room, { aqi: target.aqi, dominant: 'pm25' }, { bypassCooldown: true })
        .catch(() => {});

      results.push({
        roomId: room._id,
        room: room.name,
        building: room.buildingName,
        aqi: target.aqi,
        category: getAQICategory(target.aqi).category,
        label: target.label,
      });
    }

    memoryCache.invalidate(ROOMS_PUBLIC_CACHE_KEY);
    memoryCache.invalidatePrefix('sensor:');

    res.json({
      success: true,
      message: `Demo cycle diterapkan ke ${results.length} ruangan`,
      results
    });
  } catch (error) {
    console.error('Demo cycle error:', error);
    console.error('❌ Room route error:', error);
    res.status(500).json({ success: false, message: 'Terjadi kesalahan pada server' });
  }
});

// POST /demo-aqi — set 1 ruangan ke AQI tertentu (persist sampai reset)
router.post('/:id/demo-aqi', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const { targetAqi } = req.body;
    const target = parseInt(targetAqi, 10);

    if (isNaN(target) || target < 0 || target > 500) {
      return res.status(400).json({
        success: false,
        message: 'targetAqi harus bilangan 0-500'
      });
    }

    const room = await Room.findById(req.params.id);
    if (!room) {
      return res.status(404).json({ success: false, message: 'Room not found' });
    }

    const pm25 = aqiToPm25(target);
    const pm10 = Math.round(pm25 * 1.5);
    const co = target > 200 ? 20000 : (target > 100 ? 12000 : 2000);
    const so2 = aqiToSO2(target);
    const o3 = aqiToO3(target);
    const no2 = aqiToNO2(target);
    const temperature = target > 200 ? 33 : (target > 100 ? 30 : 26);
    const humidity = target > 200 ? 80 : (target > 100 ? 70 : 55);

    room.demoMode = true;
    room.currentAQI = target;
    room.currentData = {
      pm25, pm10, co, so2, o3, no2,
      temperature, humidity,
      updatedAt: new Date()
    };
    room.updatedAt = new Date();
    await room.save();

    await new SensorData({
      roomId: room._id,
      roomName: room.name,
      buildingName: room.buildingName,
      aqi: target,
      pm25, pm10, co, so2, o3, no2,
      temperature, humidity,
      category: getAQICategory(target).category,
      timestamp: new Date(),
    }).save();

    const io = req.app.get('socketio');
    if (io) {
      const targetIo = room.isVisibleOnDashboard === false ? io.to('admins') : io;
      targetIo.emit('dashboard-update', {
        type: 'room-data-updated',
        roomId: room._id,
        aqi: target,
        building: room.buildingName,
        timestamp: new Date()
      });
    }

    notificationService
      .evaluateAndNotify(room, { aqi: target, dominant: 'pm25' }, { bypassCooldown: true })
      .catch(() => {});

    memoryCache.invalidate(ROOMS_PUBLIC_CACHE_KEY);
    memoryCache.invalidatePrefix(`sensor:${room._id.toString()}:`);

    res.json({
      success: true,
      message: `Demo AQI diset ke ${target} untuk ${room.name}`,
      data: {
        roomId: room._id,
        roomName: room.name,
        aqi: target,
        category: getAQICategory(target).category,
        pm25, pm10, co, temperature, humidity
      }
    });
  } catch (error) {
    console.error('Demo AQI error:', error);
    console.error('❌ Room route error:', error);
    res.status(500).json({ success: false, message: 'Terjadi kesalahan pada server' });
  }
});

// POST /:id/reset-demo — matikan demoMode, room akan di-update normal
// oleh iotService pada tick berikutnya
router.post('/:id/reset-demo', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const room = await Room.findById(req.params.id);
    if (!room) {
      return res.status(404).json({ success: false, message: 'Room not found' });
    }

    room.demoMode = false;
    room.updatedAt = new Date();
    await room.save();

    memoryCache.invalidate(ROOMS_PUBLIC_CACHE_KEY);

    res.json({
      success: true,
      message: `Demo mode untuk ${room.name} dimatikan. Data akan update otomatis.`,
    });
  } catch (error) {
    console.error('❌ Room route error:', error);
    res.status(500).json({ success: false, message: 'Terjadi kesalahan pada server' });
  }
});

// ============================================================
// ROUTE UMUM
// ============================================================

// GET change history of a room (admin only)
router.get('/:id/history', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({
        success: false,
        message: 'Format ID ruangan tidak valid'
      });
    }

    const room = await Room.findById(req.params.id).populate(
      'lastEditedBy',
      'name username adminId'
    );

    if (!room) {
      return res.status(404).json({
        success: false,
        message: 'Ruangan tidak ditemukan'
      });
    }

    const iotDeviceName = await resolveDeviceName(room.iotDeviceId);
    await ensureInitialHistory({
      entityType: 'room',
      entityId: room._id,
      snapshot: buildRoomSnapshot(room, iotDeviceName),
      createdAt: room.createdAt,
      editedBy: room.lastEditedBy,
      editedByName: room.lastEditedByName,
      editedByAdminId:
        room.lastEditedBy?.adminId || room.lastEditedByAdminId || null,
    });

    const history = await getFormattedChangeHistory({
      entityType: 'room',
      entityId: room._id,
      includeAdminId: isSuperAdminReq(req),
    });

    res.json({
      success: true,
      entityType: 'room',
      entityId: room._id.toString(),
      entityName: room.name,
      count: history.length,
      data: history,
    });
  } catch (error) {
    console.error('Error fetching room history:', error);
    res.status(500).json({
      success: false,
      message: 'Gagal memuat historis perubahan ruangan'
    });
  }
});

// GET single room
router.get('/:id', optionalAdminMiddleware, async (req, res) => {
  try {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid room ID format'
      });
    }

    const includeAdminId = isSuperAdminReq(req);
    const room = await Room.findById(req.params.id)
      .populate('building', 'name code')
      .populate('lastEditedBy', 'name username adminId');

    if (!room || (!req.isAdmin && room.isVisibleOnDashboard === false)) {
      return res.status(404).json({
        success: false,
        message: 'Room not found'
      });
    }

    // ✅ Konsisten dengan GET / — sertakan nama device.
    const roomObj = formatLastEdited(room, { includeAdminId });
    roomObj.iotDeviceName = await resolveDeviceName(room.iotDeviceId);

    res.json({
      success: true,
      data: roomObj
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Error fetching room'
    });
  }
});

// POST create room (admin only)
router.post('/', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const { name, buildingId, iotDeviceId } = req.body;
    const io = req.app.get('socketio');

    if (!name) {
      return res.status(400).json({ success: false, message: 'Room name is required' });
    }

    if (!buildingId) {
      return res.status(400).json({ success: false, message: 'Building ID is required' });
    }

    const building = await Building.findById(buildingId);
    if (!building) {
      return res.status(404).json({ success: false, message: 'Building not found' });
    }

    if (!iotDeviceId) {
      return res.status(400).json({
        success: false,
        message: 'IoT Device ID is required'
      });
    }

    const existingRoom = await Room.findOne({ name: name.trim(), building: buildingId });
    if (existingRoom) {
      return res.status(400).json({
        success: false,
        message: 'Nama ruangan sudah ada di gedung ini, silahkan ganti nama atau pilih gedung lain'
      });
    }

    const room = new Room({
      name: name.trim(),
      building: buildingId,
      buildingName: building.name,
      iotDeviceId: iotDeviceId,
      currentAQI: null,        // ✅ no_data sampai poll pertama
      currentData: {
        pm25: null, pm10: null, co: null,
        so2: null, o3: null, no2: null,
        temperature: null, humidity: null,
        updatedAt: new Date()
      },
      lastEditedAt: new Date(),
      lastEditedBy: req.user?.id || null,
      lastEditedByName: req.user?.displayName || req.user?.username || null,
      lastEditedByAdminId: req.user?.adminId || null,
      createdAt: new Date(),
      updatedAt: new Date()
    });

    await room.save();

    const createdDeviceName = await resolveDeviceName(room.iotDeviceId);
    await recordChangeHistory({
      io,
      entityType: 'room',
      entityId: room._id,
      action: 'create',
      isInitial: true,
      snapshot: buildRoomSnapshot(room, createdDeviceName),
      editedAt: room.createdAt,
      user: req.user,
    });

    building.roomCount = await Room.countDocuments({ building: buildingId });
    await building.save();

    await room.populate('lastEditedBy', 'name username adminId');
    memoryCache.invalidate(ROOMS_PUBLIC_CACHE_KEY);
    if (io) broadcastRoomUpdate(io, room, 'created', null, createdDeviceName);
    res.status(201).json({
      success: true,
      message: 'Room created successfully',
      data: formatLastEdited(room, { includeAdminId: isSuperAdminReq(req) })
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Error creating room'
    });
  }
});

// PUT update room (admin only)
router.put('/:id', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const { name, buildingId, iotDeviceId } = req.body;
    const io = req.app.get('socketio');

    const room = await Room.findById(req.params.id)
      .populate('building', 'name')
      .populate('lastEditedBy', 'name username adminId');
    if (!room) {
      return res.status(404).json({ success: false, message: 'Room not found' });
    }

    const preEditDeviceName = await resolveDeviceName(room.iotDeviceId);
    const preEditSnapshot = buildRoomSnapshot(room, preEditDeviceName);
    const preEditLastEditedBy = room.lastEditedBy;
    const preEditLastEditedByName = room.lastEditedByName;
    const preEditLastEditedByAdminId = room.lastEditedByAdminId || null;

    const oldData = {
      name: room.name,
      buildingId: room.building._id ? room.building._id.toString() : room.building.toString(),
      buildingName: room.buildingName,
      iotDeviceId: room.iotDeviceId || null
    };

    console.log(`🔄 Room update request for: ${room.name}`);

    if (iotDeviceId !== undefined && !iotDeviceId) {
      return res.status(400).json({
        success: false,
        message: 'IoT Device ID is required'
      });
    }

    let buildingChanged = false;
    let oldBuildingId = null;
    let newBuilding = null;

    if (buildingId && buildingId !== room.building.toString()) {
      newBuilding = await Building.findById(buildingId);
      if (!newBuilding) {
        return res.status(404).json({ success: false, message: 'Building not found' });
      }

      const existingRoom = await Room.findOne({
        name: name || room.name,
        building: buildingId,
        _id: { $ne: room._id }
      });

      if (existingRoom) {
        return res.status(400).json({
          success: false,
          message: 'Room name already exists in the new building'
        });
      }

      oldBuildingId = room.building;
      room.building = buildingId;
      room.buildingName = newBuilding.name;
      buildingChanged = true;
    } else if (name && name !== room.name) {
      const existingRoom = await Room.findOne({
        name: name,
        building: room.building,
        _id: { $ne: room._id }
      });

      if (existingRoom) {
        return res.status(400).json({
          success: false,
          message: 'Nama ruangan sudah ada di gedung ini, silahkan ganti nama atau pilih gedung lain'
        });
      }
    }

    if (name) {
      room.name = name.trim();
    }

    const prevIotDeviceId = oldData.iotDeviceId || null;

    if (iotDeviceId !== undefined) {
      room.iotDeviceId = iotDeviceId;
    }
    room.updatedAt = new Date();

    const deviceChanged = prevIotDeviceId !== (room.iotDeviceId || null);

    if (deviceChanged) {
      room.currentAQI = null;
      room.currentData = {
        pm25: null, pm10: null, co: null,
        so2: null, o3: null, no2: null,
        temperature: null, humidity: null,
        updatedAt: new Date()
      };
      console.log(
        `🔄 Room "${room.name}" device changed (${prevIotDeviceId} → ${room.iotDeviceId}). Data direset.`
      );
    }

    if (!buildingChanged) {
      const currentBuilding = await Building.findById(room.building);
      if (currentBuilding && room.buildingName !== currentBuilding.name) {
        room.buildingName = currentBuilding.name;
      }
    }

    const editNow = new Date();
    room.lastEditedAt = editNow;
    room.lastEditedBy = req.user?.id || null;
    room.lastEditedByName = req.user?.displayName || req.user?.username || null;
    room.lastEditedByAdminId = req.user?.adminId || null;
    room.updatedAt = editNow;

    await ensureInitialHistory({
      entityType: 'room',
      entityId: room._id,
      snapshot: preEditSnapshot,
      createdAt: room.createdAt,
      editedBy: preEditLastEditedBy,
      editedByName: preEditLastEditedByName,
      editedByAdminId:
        preEditLastEditedBy?.adminId || preEditLastEditedByAdminId || null,
    });

    await room.save();

    const updatedDeviceName = await resolveDeviceName(room.iotDeviceId);
    await recordChangeHistory({
      io,
      entityType: 'room',
      entityId: room._id,
      action: 'update',
      snapshot: buildRoomSnapshot(room, updatedDeviceName),
      editedAt: editNow,
      user: req.user,
    });

    let deviceFetchStatus = null;

    if (deviceChanged && room.iotDeviceId) {
      try {
        const iotService = require('../services/iotService');
        const fetchResult = await iotService.forceUpdateRoom(room._id.toString());

        if (fetchResult.success) {
          deviceFetchStatus = 'success';

          const refreshed = await Room.findById(room._id).populate('building', 'name');
          if (refreshed) {
            room.currentAQI = refreshed.currentAQI;
            room.currentData = refreshed.currentData;
            room.updatedAt = refreshed.updatedAt;
          }

          console.log(`✅ Device baru langsung fetch: AQI ${room.currentAQI}`);
        } else {
          deviceFetchStatus = 'failed';
          console.warn(
            `⚠️  Force-fetch device baru gagal: ${fetchResult.message}. Data akan diupdate pada poll berikutnya.`
          );
        }
      } catch (iotError) {
        deviceFetchStatus = 'error';
        console.error('⚠️  Error force-fetch device baru:', iotError.message);
      }
    }

    if (buildingChanged) {
      if (oldBuildingId) {
        const oldBuilding = await Building.findById(oldBuildingId);
        if (oldBuilding) {
          oldBuilding.roomCount = await Room.countDocuments({ building: oldBuildingId });
          await oldBuilding.save();

          if (io) {
            const targetIo = room.isVisibleOnDashboard === false ? io.to('admins') : io;
            targetIo.emit('building-updated', {
              action: 'room-removed',
              buildingId: oldBuildingId,
              roomId: room._id,
              roomName: room.name,
              timestamp: new Date()
            });
          }
        }
      }

      if (newBuilding) {
        newBuilding.roomCount = await Room.countDocuments({ building: buildingId });
        await newBuilding.save();

        if (io) {
          const targetIo = room.isVisibleOnDashboard === false ? io.to('admins') : io;
          targetIo.emit('building-updated', {
            action: 'room-added',
            buildingId: buildingId,
            roomId: room._id,
            roomName: room.name,
            timestamp: new Date()
          });
        }
      }
    } else {
      const currentBuilding = await Building.findById(room.building);
      if (currentBuilding) {
        currentBuilding.roomCount = await Room.countDocuments({ building: room.building });
        await currentBuilding.save();
      }
    }

    await room.populate('lastEditedBy', 'name username adminId');
    if (io) {
      broadcastRoomUpdate(io, room, 'updated', oldData, updatedDeviceName);

      if (name && name !== oldData.name) {
        const targetIo = room.isVisibleOnDashboard === false ? io.to('admins') : io;
        targetIo.emit('room-name-changed-immediate', {
          roomId: room._id,
          oldName: oldData.name,
          newName: room.name,
          buildingName: room.buildingName,
          timestamp: new Date()
        });
      }
    }

    const changes = {
      nameChanged: name && name !== oldData.name,
      buildingChanged: buildingChanged,
      deviceChanged: deviceChanged,
      deviceFetchStatus: deviceFetchStatus
    };

    let responseMessage = 'Room updated successfully';
    if (deviceChanged) {
      if (deviceFetchStatus === 'success') {
        responseMessage = 'Room updated & data partikel device baru berhasil dimuat.';
      } else if (deviceFetchStatus === 'failed' || deviceFetchStatus === 'error') {
        responseMessage = 'Room updated. Data partikel akan dimuat pada poll berikutnya karena device baru tidak merespons.';
      } else {
        responseMessage = 'Room updated.';
      }
    }

    memoryCache.invalidate(ROOMS_PUBLIC_CACHE_KEY);
    await room.populate('lastEditedBy', 'name username adminId');
    res.json({
      success: true,
      message: responseMessage,
      data: formatLastEdited(room, { includeAdminId: isSuperAdminReq(req) }),
      changes: changes
    });
  } catch (error) {
    console.error('❌ Error updating room:', error);
    res.status(500).json({
      success: false,
      message: 'Error updating room'
    });
  }
});

// PUT toggle visibilitas ruangan di dashboard (admin only)
router.put('/:id/visibility', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const { isVisibleOnDashboard } = req.body;
    if (typeof isVisibleOnDashboard !== 'boolean') {
      return res.status(400).json({
        success: false,
        message: 'isVisibleOnDashboard harus berupa boolean (true/false)'
      });
    }

    const existingRoom = await Room.findById(req.params.id).populate(
      'lastEditedBy',
      'name username adminId'
    );
    if (!existingRoom) {
      return res.status(404).json({
        success: false,
        message: 'Room not found'
      });
    }

    const iotDeviceName = await resolveDeviceName(existingRoom.iotDeviceId);
    const preToggleSnapshot = buildRoomSnapshot(existingRoom, iotDeviceName);
    const visibilityChanged =
      (existingRoom.isVisibleOnDashboard !== false) !== isVisibleOnDashboard;

    await ensureInitialHistory({
      entityType: 'room',
      entityId: existingRoom._id,
      snapshot: preToggleSnapshot,
      createdAt: existingRoom.createdAt,
      editedBy: existingRoom.lastEditedBy,
      editedByName: existingRoom.lastEditedByName,
      editedByAdminId:
        existingRoom.lastEditedBy?.adminId || existingRoom.lastEditedByAdminId || null,
    });

    const editNow = new Date();
    const room = await Room.findByIdAndUpdate(
      req.params.id,
      {
        $set: {
          isVisibleOnDashboard,
          lastEditedAt: editNow,
          lastEditedBy: req.user?.id || null,
          lastEditedByName: req.user?.displayName || req.user?.username || null,
          lastEditedByAdminId: req.user?.adminId || null,
          updatedAt: editNow,
        },
      },
      { new: true }
    )
      .populate('building', 'name code')
      .populate('lastEditedBy', 'name username adminId');

    const io = req.app.get('socketio');
    if (visibilityChanged) {
      await recordChangeHistory({
        io,
        entityType: 'room',
        entityId: room._id,
        action: 'update',
        snapshot: buildRoomSnapshot(room, iotDeviceName),
        editedAt: editNow,
        user: req.user,
      });
    }

    memoryCache.invalidate(ROOMS_PUBLIC_CACHE_KEY);
    const roomObj = formatLastEdited(room, { includeAdminId: isSuperAdminReq(req) });
    roomObj.iotDeviceName = iotDeviceName;

    res.json({
      success: true,
      message: isVisibleOnDashboard
        ? `Ruangan ${room.name} ditampilkan di dashboard`
        : `Ruangan ${room.name} disembunyikan dari dashboard`,
      data: roomObj
    });

    // Broadcast secara non-blocking agar respons HTTP ke pengirim langsung kembali
    if (io) {
      broadcastRoomUpdate(
        io,
        room,
        'visibility-updated',
        null,
        iotDeviceName
      ).catch((broadcastErr) => {
        console.error('❌ Broadcast visibility error:', broadcastErr.message);
      });
    }
  } catch (error) {
    console.error('❌ Error updating room visibility:', error);
    res.status(500).json({
      success: false,
      message: 'Gagal memperbarui visibilitas ruangan'
    });
  }
});

// DELETE room (admin only) — cascade delete seluruh riwayat SensorData ruangan
router.delete('/:id', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const io = req.app.get('socketio');
    const room = await Room.findById(req.params.id);

    if (!room) {
      return res.status(404).json({ success: false, message: 'Room not found' });
    }

    const buildingId = room.building;
    const wasVisible = room.isVisibleOnDashboard !== false;
    const roomData = {
      id: room._id,
      name: room.name,
      buildingName: room.buildingName
    };

    // Hapus dokumen ruangan lebih dulu agar tidak ada push IoT baru yang masuk
    // saat proses penghapusan riwayat SensorData sedang berlangsung.
    await room.deleteOne();

    const [sensorDeleteResult] = await Promise.all([
      SensorData.deleteMany({ roomId: room._id }),
      deleteEntityChangeHistory({
        io,
        entityType: 'room',
        entityId: room._id,
      }),
    ]);
    console.log(
      `🗑️ Deleted room ${room.name} (${room._id}) + ${sensorDeleteResult.deletedCount} SensorData records`
    );

    const building = await Building.findById(buildingId);
    if (building) {
      building.roomCount = await Room.countDocuments({ building: buildingId });
      await building.save();

      if (io) {
        const targetIo = wasVisible ? io : io.to('admins');
        targetIo.emit('building-updated', {
          action: 'room-deleted',
          buildingId: buildingId,
          room: roomData,
          timestamp: new Date()
        });
      }
    }

    if (io) {
      const targetIo = wasVisible ? io : io.to('admins');
      const targetRoomIo = wasVisible ? io.to(room._id.toString()) : io.to('admins');

      targetIo.emit('room-deleted', {
        roomId: room._id,
        roomName: room.name,
        buildingName: room.buildingName,
        timestamp: new Date()
      });

      targetRoomIo.emit('room-updated', {
        action: 'deleted',
        room: roomData,
        timestamp: new Date()
      });
    }

    memoryCache.invalidate(ROOMS_PUBLIC_CACHE_KEY);
    memoryCache.invalidatePrefix(`sensor:${room._id.toString()}:`);

    res.json({
      success: true,
      message: 'Room deleted successfully',
      deletedSensorDataCount: sensorDeleteResult.deletedCount
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Error deleting room'
    });
  }
});

// Force refresh 1 ruangan (request coalescing + cooldown 8 detik per ruangan)
// Menarik data terbaru langsung dari device IoT ruangan tanpa menunggu push.
const _lastRoomRefreshAt = new Map();
const _inFlightRoomRefresh = new Map();
const ROOM_REFRESH_COOLDOWN_MS = 8000;

router.post('/:id/force-refresh', optionalAdminMiddleware, async (req, res) => {
  try {
    const roomId = req.params.id;
    if (!mongoose.Types.ObjectId.isValid(roomId)) {
      return res.status(400).json({ success: false, message: 'Invalid room ID format' });
    }

    const room = await Room.findById(roomId)
      .select('name isVisibleOnDashboard iotDeviceId')
      .lean();

    if (!room || (!req.isAdmin && room.isVisibleOnDashboard === false)) {
      return res.status(404).json({ success: false, message: 'Room not found' });
    }

    let pollResult = null;
    let coalesced = false;
    let throttled = false;

    const existingRefresh = _inFlightRoomRefresh.get(roomId);
    if (existingRefresh) {
      coalesced = true;
      pollResult = await existingRefresh;
    } else {
      const now = Date.now();
      const lastAt = _lastRoomRefreshAt.get(roomId) || 0;

      if (now - lastAt >= ROOM_REFRESH_COOLDOWN_MS) {
        _lastRoomRefreshAt.set(roomId, now);
        if (room.iotDeviceId) {
          const iotService = require('../services/iotService');
          const refreshPromise = (async () => {
            try {
              return await iotService.forceUpdateRoom(room._id.toString());
            } finally {
              memoryCache.invalidate(ROOMS_PUBLIC_CACHE_KEY);
              memoryCache.invalidate(`sensor:${roomId}:24h`);
              _inFlightRoomRefresh.delete(roomId);
            }
          })();
          _inFlightRoomRefresh.set(roomId, refreshPromise);
          pollResult = await refreshPromise;
        }
      } else {
        throttled = true;
      }
    }

    const freshRoom = await Room.findById(roomId)
      .populate('building', 'name code')
      .populate('lastEditedBy', 'name username adminId')
      .lean();
    const roomObj = formatLastEdited(freshRoom || room, {
      includeAdminId: isSuperAdminReq(req),
    });
    roomObj.iotDeviceName = await resolveDeviceName(roomObj.iotDeviceId);

    res.json({
      success: true,
      ...(coalesced ? { coalesced: true } : {}),
      ...(throttled ? { throttled: true } : {}),
      message: throttled
        ? 'Data ruangan baru saja diperbarui'
        : 'Force refresh ruangan selesai',
      roomId: roomObj._id,
      roomName: roomObj.name,
      data: roomObj,
      pollResult,
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Error forcing refresh'
    });
  }
});

// Sync building name
router.post('/:id/sync-building', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const io = req.app.get('socketio');
    const room = await Room.findById(req.params.id).populate('building', 'name');

    if (!room) {
      return res.status(404).json({ success: false, message: 'Room not found' });
    }

    const oldBuildingName = room.buildingName;
    const newBuildingName = room.building.name;

    if (oldBuildingName !== newBuildingName) {
      room.buildingName = newBuildingName;
      room.updatedAt = new Date();
      await room.save();

      if (io) {
        const targetIo = room.isVisibleOnDashboard === false ? io.to('admins') : io;
        targetIo.emit('room-building-synced', {
          roomId: room._id,
          oldBuildingName: oldBuildingName,
          newBuildingName: newBuildingName,
          timestamp: new Date()
        });
      }

      memoryCache.invalidate(ROOMS_PUBLIC_CACHE_KEY);

      res.json({
        success: true,
        message: 'Building name synced',
        oldBuildingName,
        newBuildingName
      });
    } else {
      res.json({
        success: true,
        message: 'Building name already synced',
        buildingName: newBuildingName
      });
    }
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Error syncing building name'
    });
  }
});

module.exports = router;