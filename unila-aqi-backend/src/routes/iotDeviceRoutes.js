const express = require('express');
const mongoose = require('mongoose');
const net = require('net');
const router = express.Router();
const IoTDevice = require('../models/IoTDevice');
const { authMiddleware, adminMiddleware } = require('../middleware/authMiddleware');
const { formatLastEdited, isSuperAdminReq } = require('../utils/editAudit');
const {
  nextMonotonicEditDate,
  parseExpectedLastEditedAt,
  datesEqual,
  buildLastEditedAtFilter,
  snapshotsEqual,
  buildConflictPayload,
} = require('../utils/concurrency');
const {
  buildIoTDeviceSnapshot,
  ensureInitialHistory,
  recordChangeHistory,
  getFormattedChangeHistory,
  deleteEntityChangeHistory,
  attachAuditMetadata,
  attachSingleAuditMetadata,
  resolveAuditBroadcastFields,
} = require('../utils/changeHistory');

function isPrivateHost(hostname) {
  const host = String(hostname || '').toLowerCase().replace(/^\[|\]$/g, '');

  if (
    host === 'localhost' ||
    host.endsWith('.localhost') ||
    host.endsWith('.local') ||
    host === '::1' ||
    host === '::'
  ) {
    return true;
  }

  // IPv4-mapped IPv6 (e.g. ::ffff:127.0.0.1)
  if (host.startsWith('::ffff:')) {
    return isPrivateHost(host.slice(7));
  }

  // IPv6 unique local (fc00::/7) & link-local (fe80::/10)
  if (host.startsWith('fc') || host.startsWith('fd') || host.startsWith('fe80:')) {
    return true;
  }

  if (net.isIPv4(host)) {
    const [a, b] = host.split('.').map(Number);
    if (
      a === 0 ||
      a === 10 ||
      a === 127 ||
      (a === 169 && b === 254) ||
      (a === 172 && b >= 16 && b <= 31) ||
      (a === 192 && b === 168) ||
      (a === 100 && b >= 64 && b <= 127)
    ) {
      return true;
    }
  }

  return false;
}

function validateIoTEndpoint(rawUrl) {
  const trimmed = String(rawUrl || '').trim();
  let parsed;

  try {
    parsed = new URL(trimmed);
  } catch (_) {
    return {
      valid: false,
      message: 'Format URL API endpoint tidak valid'
    };
  }

  if (!['http:', 'https:'].includes(parsed.protocol)) {
    return {
      valid: false,
      message: 'URL API endpoint harus menggunakan protokol http:// atau https://'
    };
  }

  const allowPrivate =
    String(process.env.ALLOW_PRIVATE_IOT_ENDPOINTS || 'false').toLowerCase() === 'true';

  if (!allowPrivate && isPrivateHost(parsed.hostname)) {
    return {
      valid: false,
      message: 'Endpoint localhost atau alamat IP privat tidak diizinkan'
    };
  }

  return { valid: true, url: trimmed };
}

// GET all IoT devices
router.get('/', authMiddleware, async (req, res) => {
  try {
    const live = req.query.live === 'true';
    const includeAdminId = isSuperAdminReq(req);

    let devices = await IoTDevice.find()
      .populate('lastEditedBy', 'name username adminId')
      .sort({ name: 1 });

    // ✅ Bila ?live=true → lakukan probe HTTP cepat ke setiap device
    // sebelum mengembalikan data, sehingga status di frontend langsung akurat.
    if (live && devices.length > 0) {
      try {
        const iotService = require('../services/iotService');
        await iotService.checkDeviceStatus(devices);

        // Re-fetch untuk dapat status yang sudah di-update
        devices = await IoTDevice.find()
          .populate('lastEditedBy', 'name username adminId')
          .sort({ name: 1 });
      } catch (checkErr) {
        console.warn('⚠️ Live status check failed:', checkErr.message);
        // Tetap lanjut dengan data cached bila check gagal
      }
    }

    const formattedDevices = await attachAuditMetadata(
      devices.map((item) => formatLastEdited(item, { includeAdminId })),
      { entityType: 'iot_device', includeAdminId }
    );

    res.json({
      success: true,
      count: formattedDevices.length,
      data: formattedDevices
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Terjadi kesalahan ketika mengambil data device iot'
    });
  }
});

// GET change history of an IoT device (admin only)
router.get('/:id/history', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({
        success: false,
        message: 'Format ID device IoT tidak valid'
      });
    }

    const device = await IoTDevice.findById(req.params.id).populate(
      'lastEditedBy',
      'name username adminId'
    );

    if (!device) {
      return res.status(404).json({
        success: false,
        message: 'Device IoT tidak ditemukan'
      });
    }

    await ensureInitialHistory({
      entityType: 'iot_device',
      entityId: device._id,
      snapshot: buildIoTDeviceSnapshot(device),
      createdAt: device.createdAt,
      editedBy: device.lastEditedBy,
      editedByName: device.lastEditedByName,
      editedByAdminId:
        device.lastEditedBy?.adminId || device.lastEditedByAdminId || null,
    });

    const history = await getFormattedChangeHistory({
      entityType: 'iot_device',
      entityId: device._id,
      includeAdminId: isSuperAdminReq(req),
    });

    res.json({
      success: true,
      entityType: 'iot_device',
      entityId: device._id.toString(),
      entityName: device.name,
      count: history.length,
      data: history,
    });
  } catch (error) {
    console.error('Error fetching IoT device history:', error);
    res.status(500).json({
      success: false,
      message: 'Gagal memuat historis perubahan device IoT'
    });
  }
});

// GET single IoT device
router.get('/:id', authMiddleware, async (req, res) => {
  try {
    const includeAdminId = isSuperAdminReq(req);
    const device = await IoTDevice.findById(req.params.id).populate(
      'lastEditedBy',
      'name username adminId'
    );

    if (!device) {
      return res.status(404).json({
        success: false,
        message: 'Device IoT tidak ditemukan'
      });
    }

    const formattedDevice = await attachSingleAuditMetadata(
      formatLastEdited(device, { includeAdminId }),
      { entityType: 'iot_device', includeAdminId }
    );

    res.json({
      success: true,
      data: formattedDevice
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Terjadi kesalahan ketika mengambil data device iot'
    });
  }
});

// POST create IoT device (admin only)
router.post('/', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const { name, description, apiEndpoint } = req.body;

    if (!name) {
      return res.status(400).json({
        success: false,
        message: 'Nama device diperlukan'
      });
    }

    if (!apiEndpoint) {
      return res.status(400).json({
        success: false,
        message: 'API endpoint dibutuhkan untuk device IoT'
      });
    }

    const endpointCheck = validateIoTEndpoint(apiEndpoint);
    if (!endpointCheck.valid) {
      return res.status(400).json({
        success: false,
        message: endpointCheck.message
      });
    }

    const existingDevice = await IoTDevice.findOne({ name: name.trim() });
    if (existingDevice) {
      return res.status(400).json({
        success: false,
        message: 'Nama Device ini sudah ada, silahkan ganti nama lain'
      });
    }

    const now = new Date();
    const device = new IoTDevice({
      name: name.trim(),
      description: description?.trim(),
      apiEndpoint: endpointCheck.url,
      status: 'offline',
      lastEditedAt: now,
      lastEditedBy: req.user?.id || null,
      lastEditedByName: req.user?.displayName || req.user?.username || null,
      lastEditedByAdminId: req.user?.adminId || null,
      createdAt: now,
      updatedAt: now
    });

    await device.save();

    await recordChangeHistory({
      io: req.app.get('socketio'),
      entityType: 'iot_device',
      entityId: device._id,
      action: 'create',
      isInitial: true,
      snapshot: buildIoTDeviceSnapshot(device),
      editedAt: now,
      user: req.user,
    });

    await device.populate('lastEditedBy', 'name username adminId');
    const createdAdminFormatted = formatLastEdited(device, { includeAdminId: false });
    const createdSuperAdminFormatted = formatLastEdited(device, { includeAdminId: true });
    const createdAuditMeta = {
      hasBeenEdited: false,
      createdByAdmin: createdAdminFormatted.lastEditedBy || null,
      createdBySuperAdmin: createdSuperAdminFormatted.lastEditedBy || null,
    };

    // Langsung cek status online/offline device yang baru ditambahkan
    try {
      const iotService = require('../services/iotService');
      await iotService.checkDeviceStatus([device]);
      iotService.broadcastDeviceEvent('created', device, createdAuditMeta);
    } catch (checkErr) {
      console.warn('⚠️ Initial status probe failed:', checkErr.message);
    }

    const createdFormatted = formatLastEdited(device, {
      includeAdminId: isSuperAdminReq(req),
    });
    createdFormatted.createdBy = createdFormatted.lastEditedBy || null;
    createdFormatted.hasBeenEdited = false;

    res.status(201).json({
      success: true,
      message: 'Device iot berhasil dibuat',
      data: createdFormatted
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Terjadi kesalahan ketika membuat device iot'
    });
  }
});

// PUT update IoT device (admin only)
router.put('/:id', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const { name, description, apiEndpoint, expectedLastEditedAt } = req.body;
    const expected = parseExpectedLastEditedAt(expectedLastEditedAt);
    const includeAdminId = isSuperAdminReq(req);

    const device = await IoTDevice.findById(req.params.id).populate(
      'lastEditedBy',
      'name username adminId'
    );

    if (!device) {
      return res.status(404).json({
        success: false,
        message: 'Device IoT tidak ditemukan'
      });
    }

    const preEditSnapshot = buildIoTDeviceSnapshot(device);
    const preEditLastEditedBy = device.lastEditedBy;
    const preEditLastEditedByName = device.lastEditedByName;
    const preEditLastEditedByAdminId = device.lastEditedByAdminId || null;

    let validatedEndpoint;
    if (apiEndpoint !== undefined) {
      if (!String(apiEndpoint).trim()) {
        return res.status(400).json({
          success: false,
          message: 'API endpoint dibutuhkan untuk device IoT'
        });
      }

      const endpointCheck = validateIoTEndpoint(apiEndpoint);
      if (!endpointCheck.valid) {
        return res.status(400).json({
          success: false,
          message: endpointCheck.message
        });
      }
      validatedEndpoint = endpointCheck.url;
    }

    const nextName = name && String(name).trim() ? String(name).trim() : device.name;
    const nextDescription =
      description !== undefined
        ? (description && String(description).trim() ? String(description).trim() : undefined)
        : device.description;
    const nextApiEndpoint = validatedEndpoint || device.apiEndpoint;

    const targetSnapshot = buildIoTDeviceSnapshot({
      name: nextName,
      description: nextDescription,
      apiEndpoint: nextApiEndpoint,
    });

    // Opsi A: bila hasil perubahan sudah sama persis dengan kondisi database saat ini,
    // anggap sukses tanpa menimpa lastEditedBy dan tanpa mencatat riwayat duplikat.
    if (snapshotsEqual(preEditSnapshot, targetSnapshot)) {
      const latestFormatted = await attachSingleAuditMetadata(
        formatLastEdited(device, { includeAdminId }),
        { entityType: 'iot_device', includeAdminId }
      );
      return res.json({
        success: true,
        noChanges: true,
        message: 'Data device IoT sudah sesuai dengan versi terbaru.',
        data: latestFormatted,
      });
    }

    // Fast-path optimistic lock: tolak jika admin lain sudah mengubah device ini
    if (
      expected.provided &&
      !expected.invalid &&
      !datesEqual(device.lastEditedAt, expected.value)
    ) {
      const latestFormatted = await attachSingleAuditMetadata(
        formatLastEdited(device, { includeAdminId }),
        { entityType: 'iot_device', includeAdminId }
      );
      return res.status(409).json(
        buildConflictPayload({
          entityLabel: 'device IoT',
          latestData: latestFormatted,
          editedBy: latestFormatted.lastEditedBy,
          editedAt: latestFormatted.lastEditedAt,
        })
      );
    }

    if (nextName !== device.name) {
      const existingDevice = await IoTDevice.findOne({
        name: nextName,
        _id: { $ne: device._id }
      });

      if (existingDevice) {
        return res.status(400).json({
          success: false,
          message: 'Nama Device ini sudah ada, silahkan ganti nama lain'
        });
      }
    }

    const endpointChanged = nextApiEndpoint !== device.apiEndpoint;

    await ensureInitialHistory({
      entityType: 'iot_device',
      entityId: device._id,
      snapshot: preEditSnapshot,
      createdAt: device.createdAt,
      editedBy: preEditLastEditedBy,
      editedByName: preEditLastEditedByName,
      editedByAdminId:
        preEditLastEditedBy?.adminId || preEditLastEditedByAdminId || null,
    });

    const now = nextMonotonicEditDate(device.lastEditedAt);
    const lockFilter = {
      _id: device._id,
      ...buildLastEditedAtFilter(
        expected.provided && !expected.invalid ? expected.value : device.lastEditedAt
      ),
    };
    const updateOps = {
      $set: {
        name: nextName,
        apiEndpoint: nextApiEndpoint,
        updatedAt: now,
        lastEditedAt: now,
        lastEditedBy: req.user?.id || null,
        lastEditedByName: req.user?.displayName || req.user?.username || null,
        lastEditedByAdminId: req.user?.adminId || null,
      },
    };
    if (nextDescription !== undefined) {
      updateOps.$set.description = nextDescription;
    } else if (description !== undefined) {
      updateOps.$unset = { description: 1 };
    }

    const updatedDevice = await IoTDevice.findOneAndUpdate(lockFilter, updateOps, {
      new: true,
    }).populate('lastEditedBy', 'name username adminId');

    if (!updatedDevice) {
      const latestDoc = await IoTDevice.findById(req.params.id).populate(
        'lastEditedBy',
        'name username adminId'
      );
      if (!latestDoc) {
        return res.status(404).json({
          success: false,
          message: 'Device IoT tidak ditemukan karena telah dihapus oleh admin lain',
        });
      }
      const latestFormatted = await attachSingleAuditMetadata(
        formatLastEdited(latestDoc, { includeAdminId }),
        { entityType: 'iot_device', includeAdminId }
      );
      if (snapshotsEqual(buildIoTDeviceSnapshot(latestDoc), targetSnapshot)) {
        return res.json({
          success: true,
          noChanges: true,
          message: 'Data device IoT sudah sesuai dengan versi terbaru.',
          data: latestFormatted,
        });
      }
      return res.status(409).json(
        buildConflictPayload({
          entityLabel: 'device IoT',
          latestData: latestFormatted,
          editedBy: latestFormatted.lastEditedBy,
          editedAt: latestFormatted.lastEditedAt,
        })
      );
    }

    await recordChangeHistory({
      io: req.app.get('socketio'),
      entityType: 'iot_device',
      entityId: updatedDevice._id,
      action: 'update',
      snapshot: buildIoTDeviceSnapshot(updatedDevice),
      editedAt: now,
      user: req.user,
    });

    await updatedDevice.populate('lastEditedBy', 'name username adminId');
    const updatedAuditMeta = await resolveAuditBroadcastFields(
      'iot_device',
      updatedDevice,
      formatLastEdited(updatedDevice, { includeAdminId: false }),
      formatLastEdited(updatedDevice, { includeAdminId: true })
    );

    try {
      const iotService = require('../services/iotService');
      if (endpointChanged) {
        await iotService.checkDeviceStatus([updatedDevice]);
        // Bila device online, langsung tarik data sekali agar perubahan filter
        // (?exclude=... / ?fields=...) segera terlihat di ruangan tanpa menunggu push.
        if (updatedDevice.status === 'online') {
          await iotService.pullDevice(updatedDevice);
        }
      }
      iotService.broadcastDeviceEvent('updated', updatedDevice, updatedAuditMeta);
    } catch (checkErr) {
      console.warn('⚠️ Updated device status probe failed:', checkErr.message);
    }

    const updatedFormatted = formatLastEdited(updatedDevice, { includeAdminId });
    updatedFormatted.createdBy = includeAdminId
      ? updatedAuditMeta.createdBySuperAdmin
      : updatedAuditMeta.createdByAdmin;
    updatedFormatted.hasBeenEdited = updatedAuditMeta.hasBeenEdited;

    res.json({
      success: true,
      message: 'Device iot berhasil diupdate',
      data: updatedFormatted
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Terjadi kesalahan ketika mengupdate device iot'
    });
  }
});

// DELETE IoT device (admin only)
router.delete('/:id', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const device = await IoTDevice.findById(req.params.id);

    if (!device) {
      return res.status(404).json({
        success: false,
        message: 'Device IoT tidak ditemukan'
      });
    }

    const Room = require('../models/Room');
    const roomCount = await Room.countDocuments({ iotDeviceId: device._id.toString() });

    if (roomCount > 0) {
      return res.status(400).json({
        success: false,
        message: 'Tidak bisa menghapus device yang masih digunakan di room. Silahkan hapus room yang menggunakan device ini terlebih dahulu.',
        roomCount: roomCount
      });
    }

    await device.deleteOne();

    await deleteEntityChangeHistory({
      io: req.app.get('socketio'),
      entityType: 'iot_device',
      entityId: device._id,
    });

    try {
      const iotService = require('../services/iotService');
      iotService.broadcastDeviceEvent('deleted', device);
    } catch (_) {}

    res.json({
      success: true,
      message: 'Device iot berhasil dihapus',
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Terjadi kesalahan ketika menghapus device iot'
    });
  }
});

// PATCH update device status
router.patch('/:id/status', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const { status, lastUpdate } = req.body;

    const device = await IoTDevice.findById(req.params.id);

    if (!device) {
      return res.status(404).json({
        success: false,
        message: 'Device IoT tidak ditemukan'
      });
    }

    const validStatuses = ['online', 'offline'];
    if (status && !validStatuses.includes(status)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid status. Must be online or offline'
      });
    }

    if (status) device.status = status;
    if (lastUpdate) device.lastUpdate = new Date(lastUpdate);
    device.updatedAt = new Date();

    await device.save();

    try {
      const iotService = require('../services/iotService');
      iotService.broadcastDeviceStatus(device);
    } catch (_) {}

    res.json({
      success: true,
      message: 'Status device berhasil diupdate',
      data: device
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Terjadi kesalahan ketika mengupdate status device'
    });
  }
});

router.post('/force-poll', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const iotService = require('../services/iotService');
    const result = await iotService.forcePollAll();

    res.json({
      success: true,
      message: 'Force polling initiated',
      ...result
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Terjadi kesalahan ketika memaksa polling'
    });
  }
});

router.get('/service/status', authMiddleware, async (req, res) => {
  try {
    const iotService = require('../services/iotService');

    const iotStatus = iotService.getStatus();

    res.json({
      success: true,
      data: {
        iot: iotStatus,
        summary: {
          iotRunning: iotStatus.isRunning,
          totalServices: iotStatus.isRunning ? 1 : 0
        }
      }
    });
  } catch (error) {
    res.status(500).json({
      success: false,
      message: 'Terjadi kesalahan ketika mengambil status service'
    });
  }
});

module.exports = router;