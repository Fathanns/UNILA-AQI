const express = require('express');
const mongoose = require('mongoose');
const router = express.Router();
const Room = require('../models/Room');
const Building = require('../models/Building');
const SensorData = require('../models/SensorData');
const IoTDevice = require('../models/IoTDevice');
const { formatLastEdited, isSuperAdminReq } = require('../utils/editAudit');
const {
  nextMonotonicEditDate,
  parseExpectedLastEditedAt,
  datesEqual,
  buildLastEditedAtFilter,
  buildConflictPayload,
} = require('../utils/concurrency');
const {
  buildRoomSnapshot,
  ensureInitialHistory,
  recordChangeHistory,
  getFormattedChangeHistory,
  deleteEntityChangeHistory,
  attachAuditMetadata,
  attachSingleAuditMetadata,
  resolveAuditBroadcastFields,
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
    const auditFields = await resolveAuditBroadcastFields(
      'room',
      room,
      adminFormatted,
      superAdminFormatted
    );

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
        createdBy: auditFields.createdByAdmin,
        hasBeenEdited: auditFields.hasBeenEdited,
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
        createdBy: auditFields.createdBySuperAdmin,
        hasBeenEdited: auditFields.hasBeenEdited,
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

// GET all rooms
// ✅ FIXED: sertakan `iotDeviceName` agar halaman Kelola Ruangan bisa
// menampilkan NAMA device yang dikaitkan (bukan label generik "Device IoT").
// Hanya 2 query paralel, jadi tidak menambah latency berarti.
router.get('/', optionalAdminMiddleware, async (req, res) => {
  try {
    const includeAdminId = isSuperAdminReq(req);
    const [rooms, devices] = await Promise.all([
      Room.find(getRoomVisibilityFilter(req.isAdmin))
        .populate('building', 'name code')
        .populate('lastEditedBy', 'name username adminId')
        .sort({ name: 1 }),
      IoTDevice.find({}, 'name'),
    ]);

    const deviceNameById = new Map(
      devices.map((device) => [device._id.toString(), device.name])
    );

    const formattedRooms = rooms.map((room) =>
      withDeviceName(formatLastEdited(room, { includeAdminId }), deviceNameById)
    );
    const data = await attachAuditMetadata(formattedRooms, {
      entityType: 'room',
      includeAdminId,
    });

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

    // ✅ Konsisten dengan GET / — sertakan nama device & audit metadata.
    const roomObj = await attachSingleAuditMetadata(
      formatLastEdited(room, { includeAdminId }),
      { entityType: 'room', includeAdminId }
    );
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

    if (!mongoose.Types.ObjectId.isValid(iotDeviceId)) {
      return res.status(400).json({
        success: false,
        message: 'ID device IoT tidak valid'
      });
    }
    const targetIoTDevice = await IoTDevice.findById(iotDeviceId).select('_id name').lean();
    if (!targetIoTDevice) {
      return res.status(404).json({
        success: false,
        message: 'Device IoT tidak ditemukan atau sudah dihapus oleh admin lain'
      });
    }

    const existingRoom = await Room.findOne({ name: name.trim(), building: buildingId });
    if (existingRoom) {
      return res.status(400).json({
        success: false,
        message: 'Nama ruangan sudah ada di gedung ini, silahkan ganti nama atau pilih gedung lain'
      });
    }

    const now = new Date();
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
        updatedAt: now
      },
      lastEditedAt: now,
      lastEditedBy: req.user?.id || null,
      lastEditedByName: req.user?.displayName || req.user?.username || null,
      lastEditedByAdminId: req.user?.adminId || null,
      createdAt: now,
      updatedAt: now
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
    if (io) broadcastRoomUpdate(io, room, 'created', null, createdDeviceName);
    const createdRoomObj = formatLastEdited(room, {
      includeAdminId: isSuperAdminReq(req),
    });
    createdRoomObj.iotDeviceName = createdDeviceName;
    createdRoomObj.createdBy = createdRoomObj.lastEditedBy || null;
    createdRoomObj.hasBeenEdited = false;

    res.status(201).json({
      success: true,
      message: 'Room created successfully',
      data: createdRoomObj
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
    const { name, buildingId, iotDeviceId, expectedLastEditedAt } = req.body;
    const expected = parseExpectedLastEditedAt(expectedLastEditedAt);
    const includeAdminId = isSuperAdminReq(req);
    const io = req.app.get('socketio');

    const room = await Room.findById(req.params.id)
      .populate('building', 'name')
      .populate('lastEditedBy', 'name username adminId');
    if (!room) {
      return res.status(404).json({ success: false, message: 'Ruangan tidak ditemukan' });
    }

    const preEditDeviceName = await resolveDeviceName(room.iotDeviceId);
    const preEditSnapshot = buildRoomSnapshot(room, preEditDeviceName);
    const preEditLastEditedBy = room.lastEditedBy;
    const preEditLastEditedByName = room.lastEditedByName;
    const preEditLastEditedByAdminId = room.lastEditedByAdminId || null;

    const currentBuildingId = room.building._id
      ? room.building._id.toString()
      : room.building.toString();

    const oldData = {
      name: room.name,
      buildingId: currentBuildingId,
      buildingName: room.buildingName,
      iotDeviceId: room.iotDeviceId || null
    };

    console.log(`🔄 Room update request for: ${room.name}`);

    if (iotDeviceId !== undefined && !iotDeviceId) {
      return res.status(400).json({
        success: false,
        message: 'Device IoT wajib dipilih'
      });
    }

    const nextName = name && String(name).trim() ? String(name).trim() : room.name;
    const nextBuildingId = buildingId ? buildingId.toString() : currentBuildingId;
    const nextIotDeviceId =
      iotDeviceId !== undefined ? iotDeviceId : (room.iotDeviceId || null);

    // Opsi A: bila hasil perubahan sudah sama persis dengan kondisi database saat ini,
    // anggap sukses tanpa menimpa lastEditedBy dan tanpa mencatat riwayat duplikat.
    if (
      nextName === room.name &&
      nextBuildingId === currentBuildingId &&
      nextIotDeviceId === oldData.iotDeviceId
    ) {
      const roomObj = await attachSingleAuditMetadata(
        formatLastEdited(room, { includeAdminId }),
        { entityType: 'room', includeAdminId }
      );
      roomObj.iotDeviceName = preEditDeviceName;
      return res.json({
        success: true,
        noChanges: true,
        message: 'Data ruangan sudah sesuai dengan versi terbaru.',
        data: roomObj,
        changes: {
          nameChanged: false,
          buildingChanged: false,
          deviceChanged: false,
          deviceFetchStatus: null,
        },
      });
    }

    // Fast-path optimistic lock: tolak jika admin lain sudah mengubah ruangan ini
    if (
      expected.provided &&
      !expected.invalid &&
      !datesEqual(room.lastEditedAt, expected.value)
    ) {
      const latestObj = await attachSingleAuditMetadata(
        formatLastEdited(room, { includeAdminId }),
        { entityType: 'room', includeAdminId }
      );
      latestObj.iotDeviceName = preEditDeviceName;
      return res.status(409).json(
        buildConflictPayload({
          entityLabel: 'ruangan',
          latestData: latestObj,
          editedBy: latestObj.lastEditedBy,
          editedAt: latestObj.lastEditedAt,
        })
      );
    }

    // Validasi keberadaan IoTDevice jika device diubah/dikirim
    if (iotDeviceId !== undefined) {
      if (!mongoose.Types.ObjectId.isValid(iotDeviceId)) {
        return res.status(400).json({
          success: false,
          message: 'ID device IoT tidak valid'
        });
      }
      const targetDevice = await IoTDevice.findById(iotDeviceId).select('_id name').lean();
      if (!targetDevice) {
        return res.status(404).json({
          success: false,
          message: 'Device IoT tidak ditemukan atau sudah dihapus oleh admin lain'
        });
      }
    }

    let buildingChanged = false;
    let oldBuildingId = null;
    let newBuilding = null;
    let nextBuildingName = room.buildingName;

    if (nextBuildingId !== currentBuildingId) {
      newBuilding = await Building.findById(nextBuildingId);
      if (!newBuilding) {
        return res.status(404).json({
          success: false,
          message: 'Gedung tujuan tidak ditemukan atau sudah dihapus'
        });
      }

      const existingRoom = await Room.findOne({
        name: nextName,
        building: nextBuildingId,
        _id: { $ne: room._id }
      });

      if (existingRoom) {
        return res.status(400).json({
          success: false,
          message: 'Nama ruangan sudah ada di gedung tujuan, silahkan ganti nama atau pilih gedung lain'
        });
      }

      oldBuildingId = currentBuildingId;
      nextBuildingName = newBuilding.name;
      buildingChanged = true;
    } else if (nextName !== room.name) {
      const existingRoom = await Room.findOne({
        name: nextName,
        building: currentBuildingId,
        _id: { $ne: room._id }
      });

      if (existingRoom) {
        return res.status(400).json({
          success: false,
          message: 'Nama ruangan sudah ada di gedung ini, silahkan ganti nama atau pilih gedung lain'
        });
      }
    }

    if (!buildingChanged) {
      const currentBuilding = await Building.findById(currentBuildingId);
      if (currentBuilding && nextBuildingName !== currentBuilding.name) {
        nextBuildingName = currentBuilding.name;
      }
    }

    const prevIotDeviceId = oldData.iotDeviceId || null;
    const deviceChanged = prevIotDeviceId !== nextIotDeviceId;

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

    const editNow = nextMonotonicEditDate(room.lastEditedAt);
    const lockFilter = {
      _id: room._id,
      ...buildLastEditedAtFilter(
        expected.provided && !expected.invalid ? expected.value : room.lastEditedAt
      ),
    };

    const setFields = {
      name: nextName,
      building: nextBuildingId,
      buildingName: nextBuildingName,
      iotDeviceId: nextIotDeviceId,
      lastEditedAt: editNow,
      lastEditedBy: req.user?.id || null,
      lastEditedByName: req.user?.displayName || req.user?.username || null,
      lastEditedByAdminId: req.user?.adminId || null,
      updatedAt: editNow,
    };

    if (deviceChanged) {
      setFields.currentAQI = null;
      setFields.currentData = {
        pm25: null, pm10: null, co: null,
        so2: null, o3: null, no2: null,
        temperature: null, humidity: null,
        updatedAt: editNow,
      };
      console.log(
        `🔄 Room "${nextName}" device changed (${prevIotDeviceId} → ${nextIotDeviceId}). Data direset.`
      );
    }

    const updatedRoom = await Room.findOneAndUpdate(
      lockFilter,
      { $set: setFields },
      { new: true }
    )
      .populate('building', 'name')
      .populate('lastEditedBy', 'name username adminId');

    if (!updatedRoom) {
      const latestDoc = await Room.findById(req.params.id)
        .populate('building', 'name')
        .populate('lastEditedBy', 'name username adminId');
      if (!latestDoc) {
        return res.status(404).json({
          success: false,
          message: 'Ruangan tidak ditemukan karena telah dihapus oleh admin lain',
        });
      }
      const latestDeviceName = await resolveDeviceName(latestDoc.iotDeviceId);
      const latestObj = await attachSingleAuditMetadata(
        formatLastEdited(latestDoc, { includeAdminId }),
        { entityType: 'room', includeAdminId }
      );
      latestObj.iotDeviceName = latestDeviceName;
      const latestBuildingId = latestDoc.building?._id
        ? latestDoc.building._id.toString()
        : latestDoc.building?.toString();

      if (
        nextName === latestDoc.name &&
        nextBuildingId === latestBuildingId &&
        nextIotDeviceId === (latestDoc.iotDeviceId || null)
      ) {
        return res.json({
          success: true,
          noChanges: true,
          message: 'Data ruangan sudah sesuai dengan versi terbaru.',
          data: latestObj,
          changes: {
            nameChanged: false,
            buildingChanged: false,
            deviceChanged: false,
            deviceFetchStatus: null,
          },
        });
      }

      return res.status(409).json(
        buildConflictPayload({
          entityLabel: 'ruangan',
          latestData: latestObj,
          editedBy: latestObj.lastEditedBy,
          editedAt: latestObj.lastEditedAt,
        })
      );
    }

    const updatedDeviceName = await resolveDeviceName(updatedRoom.iotDeviceId);
    await recordChangeHistory({
      io,
      entityType: 'room',
      entityId: updatedRoom._id,
      action: 'update',
      snapshot: buildRoomSnapshot(updatedRoom, updatedDeviceName),
      editedAt: editNow,
      user: req.user,
    });

    let deviceFetchStatus = null;

    if (deviceChanged && updatedRoom.iotDeviceId) {
      try {
        const iotService = require('../services/iotService');
        const fetchResult = await iotService.forceUpdateRoom(updatedRoom._id.toString());

        if (fetchResult.success) {
          deviceFetchStatus = 'success';

          const refreshed = await Room.findById(updatedRoom._id).populate('building', 'name');
          if (refreshed) {
            updatedRoom.currentAQI = refreshed.currentAQI;
            updatedRoom.currentData = refreshed.currentData;
            updatedRoom.updatedAt = refreshed.updatedAt;
          }

          console.log(`✅ Device baru langsung fetch: AQI ${updatedRoom.currentAQI}`);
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
            const targetIo = updatedRoom.isVisibleOnDashboard === false ? io.to('admins') : io;
            targetIo.emit('building-updated', {
              action: 'room-removed',
              buildingId: oldBuildingId,
              roomId: updatedRoom._id,
              roomName: updatedRoom.name,
              timestamp: new Date()
            });
          }
        }
      }

      if (newBuilding) {
        newBuilding.roomCount = await Room.countDocuments({ building: nextBuildingId });
        await newBuilding.save();

        if (io) {
          const targetIo = updatedRoom.isVisibleOnDashboard === false ? io.to('admins') : io;
          targetIo.emit('building-updated', {
            action: 'room-added',
            buildingId: nextBuildingId,
            roomId: updatedRoom._id,
            roomName: updatedRoom.name,
            timestamp: new Date()
          });
        }
      }
    } else {
      const currentBuilding = await Building.findById(updatedRoom.building);
      if (currentBuilding) {
        currentBuilding.roomCount = await Room.countDocuments({ building: updatedRoom.building });
        await currentBuilding.save();
      }
    }

    await updatedRoom.populate('lastEditedBy', 'name username adminId');
    if (io) {
      broadcastRoomUpdate(io, updatedRoom, 'updated', oldData, updatedDeviceName);

      if (updatedRoom.name !== oldData.name) {
        const targetIo = updatedRoom.isVisibleOnDashboard === false ? io.to('admins') : io;
        targetIo.emit('room-name-changed-immediate', {
          roomId: updatedRoom._id,
          oldName: oldData.name,
          newName: updatedRoom.name,
          buildingName: updatedRoom.buildingName,
          timestamp: new Date()
        });
      }
    }

    const changes = {
      nameChanged: updatedRoom.name !== oldData.name,
      buildingChanged: buildingChanged,
      deviceChanged: deviceChanged,
      deviceFetchStatus: deviceFetchStatus
    };

    let responseMessage = 'Ruangan berhasil diperbarui';
    if (deviceChanged) {
      if (deviceFetchStatus === 'success') {
        responseMessage = 'Ruangan diperbarui & data partikel device baru berhasil dimuat.';
      } else if (deviceFetchStatus === 'failed' || deviceFetchStatus === 'error') {
        responseMessage = 'Ruangan diperbarui. Data partikel akan dimuat pada poll berikutnya karena device baru tidak merespons.';
      } else {
        responseMessage = 'Ruangan berhasil diperbarui.';
      }
    }

    const formattedRoom = await attachSingleAuditMetadata(
      formatLastEdited(updatedRoom, { includeAdminId }),
      { entityType: 'room', includeAdminId }
    );
    formattedRoom.iotDeviceName = updatedDeviceName;
    res.json({
      success: true,
      message: responseMessage,
      data: formattedRoom,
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
    const currentVisible = existingRoom.isVisibleOnDashboard !== false;
    const visibilityChanged = currentVisible !== isVisibleOnDashboard;

    // Opsi A: bila visibilitas sudah sesuai, tidak perlu menulis ulang / membuat riwayat duplikat
    if (!visibilityChanged) {
      const includeAdminId = isSuperAdminReq(req);
      const roomObj = await attachSingleAuditMetadata(
        formatLastEdited(existingRoom, { includeAdminId }),
        { entityType: 'room', includeAdminId }
      );
      roomObj.iotDeviceName = iotDeviceName;
      return res.json({
        success: true,
        noChanges: true,
        message: isVisibleOnDashboard
          ? `Ruangan ${existingRoom.name} sudah ditampilkan di dashboard`
          : `Ruangan ${existingRoom.name} sudah disembunyikan dari dashboard`,
        data: roomObj,
      });
    }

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

    const editNow = nextMonotonicEditDate(existingRoom.lastEditedAt);
    const visibilityFilter = currentVisible
      ? { _id: existingRoom._id, isVisibleOnDashboard: { $ne: false } }
      : { _id: existingRoom._id, isVisibleOnDashboard: false };

    const room = await Room.findOneAndUpdate(
      visibilityFilter,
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

    if (!room) {
      const latestDoc = await Room.findById(req.params.id)
        .populate('building', 'name code')
        .populate('lastEditedBy', 'name username adminId');
      if (!latestDoc) {
        return res.status(404).json({
          success: false,
          message: 'Ruangan tidak ditemukan',
        });
      }
      const includeAdminId = isSuperAdminReq(req);
      const latestObj = await attachSingleAuditMetadata(
        formatLastEdited(latestDoc, { includeAdminId }),
        { entityType: 'room', includeAdminId }
      );
      latestObj.iotDeviceName = await resolveDeviceName(latestDoc.iotDeviceId);
      return res.json({
        success: true,
        noChanges: true,
        message: isVisibleOnDashboard
          ? `Ruangan ${latestDoc.name} sudah ditampilkan di dashboard`
          : `Ruangan ${latestDoc.name} sudah disembunyikan dari dashboard`,
        data: latestObj,
      });
    }

    const io = req.app.get('socketio');
    await recordChangeHistory({
      io,
      entityType: 'room',
      entityId: room._id,
      action: 'update',
      snapshot: buildRoomSnapshot(room, iotDeviceName),
      editedAt: editNow,
      user: req.user,
    });

    const includeAdminId = isSuperAdminReq(req);
    const roomObj = await attachSingleAuditMetadata(
      formatLastEdited(room, { includeAdminId }),
      { entityType: 'room', includeAdminId }
    );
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

// Force refresh 1 ruangan (publik + throttle ringan 2 detik per ruangan)
// Menarik data terbaru langsung dari device IoT ruangan tanpa menunggu push.
const _lastRoomRefreshAt = new Map();
const ROOM_REFRESH_COOLDOWN_MS = 2000;

router.post('/:id/force-refresh', optionalAdminMiddleware, async (req, res) => {
  try {
    const roomId = req.params.id;
    if (!mongoose.Types.ObjectId.isValid(roomId)) {
      return res.status(400).json({ success: false, message: 'Invalid room ID format' });
    }

    const room = await Room.findById(roomId)
      .populate('building', 'name code')
      .populate('lastEditedBy', 'name username adminId');

    if (!room || (!req.isAdmin && room.isVisibleOnDashboard === false)) {
      return res.status(404).json({ success: false, message: 'Room not found' });
    }

    const now = Date.now();
    const lastAt = _lastRoomRefreshAt.get(roomId) || 0;
    let pollResult = null;

    if (now - lastAt >= ROOM_REFRESH_COOLDOWN_MS) {
      _lastRoomRefreshAt.set(roomId, now);
      if (room.iotDeviceId) {
        const iotService = require('../services/iotService');
        pollResult = await iotService.forceUpdateRoom(room._id.toString());
      }
    }

    const includeAdminId = isSuperAdminReq(req);
    const freshRoom = await Room.findById(roomId)
      .populate('building', 'name code')
      .populate('lastEditedBy', 'name username adminId');
    const roomObj = await attachSingleAuditMetadata(
      formatLastEdited(freshRoom || room, { includeAdminId }),
      { entityType: 'room', includeAdminId }
    );
    roomObj.iotDeviceName = await resolveDeviceName(roomObj.iotDeviceId);

    res.json({
      success: true,
      message: 'Force refresh ruangan selesai',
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