const express = require('express');
const mongoose = require('mongoose');
const router = express.Router();
const Building = require('../models/Building');
const Room = require('../models/Room');
const {
  authMiddleware,
  adminMiddleware,
  optionalAdminMiddleware,
} = require('../middleware/authMiddleware');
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
  buildBuildingSnapshot,
  ensureInitialHistory,
  recordChangeHistory,
  getFormattedChangeHistory,
  deleteEntityChangeHistory,
  attachAuditMetadata,
  attachSingleAuditMetadata,
} = require('../utils/changeHistory');

// GET all buildings (public)
router.get('/', optionalAdminMiddleware, async (req, res) => {
  try {
    const includeAdminId = isSuperAdminReq(req);
    const buildings = await Building.find()
      .populate('lastEditedBy', 'name username adminId')
      .sort({ name: 1 });

    const formattedBuildings = await attachAuditMetadata(
      buildings.map((item) => formatLastEdited(item, { includeAdminId })),
      { entityType: 'building', includeAdminId }
    );

    res.json({
      success: true,
      count: formattedBuildings.length,
      data: formattedBuildings
    });
  } catch (error) {
    console.error('Error fetching buildings:', error);
    res.status(500).json({
      success: false,
      message: 'Gagal memuat data gedung'
    });
  }
});

// GET change history of a building (admin only)
router.get('/:id/history', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    if (!mongoose.Types.ObjectId.isValid(req.params.id)) {
      return res.status(400).json({
        success: false,
        message: 'Format ID gedung tidak valid'
      });
    }

    const building = await Building.findById(req.params.id).populate(
      'lastEditedBy',
      'name username adminId'
    );

    if (!building) {
      return res.status(404).json({
        success: false,
        message: 'Gedung tidak ditemukan'
      });
    }

    await ensureInitialHistory({
      entityType: 'building',
      entityId: building._id,
      snapshot: buildBuildingSnapshot(building),
      createdAt: building.createdAt,
      editedBy: building.lastEditedBy,
      editedByName: building.lastEditedByName,
      editedByAdminId:
        building.lastEditedBy?.adminId || building.lastEditedByAdminId || null,
    });

    const history = await getFormattedChangeHistory({
      entityType: 'building',
      entityId: building._id,
      includeAdminId: isSuperAdminReq(req),
    });

    res.json({
      success: true,
      entityType: 'building',
      entityId: building._id.toString(),
      entityName: building.name,
      count: history.length,
      data: history,
    });
  } catch (error) {
    console.error('Error fetching building history:', error);
    res.status(500).json({
      success: false,
      message: 'Gagal memuat historis perubahan gedung'
    });
  }
});

// GET single building (public)
router.get('/:id', optionalAdminMiddleware, async (req, res) => {
  try {
    const includeAdminId = isSuperAdminReq(req);
    const building = await Building.findById(req.params.id).populate(
      'lastEditedBy',
      'name username adminId'
    );

    if (!building) {
      return res.status(404).json({
        success: false,
        message: 'Gedung tidak ditemukan'
      });
    }

    const formattedBuilding = await attachSingleAuditMetadata(
      formatLastEdited(building, { includeAdminId }),
      { entityType: 'building', includeAdminId }
    );

    res.json({
      success: true,
      data: formattedBuilding
    });
  } catch (error) {
    console.error('Error fetching building:', error);
    res.status(500).json({
      success: false,
      message: 'Gagal memuat data gedung'
    });
  }
});

// POST create building (admin only)
router.post('/', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const { name, code, description } = req.body;

    if (!name || !name.trim()) {
      return res.status(400).json({
        success: false,
        message: 'Nama gedung wajib diisi'
      });
    }

    if (!code || !String(code).trim()) {
      return res.status(400).json({
        success: false,
        message: 'Kode gedung wajib diisi'
      });
    }

    const normalizedCode = String(code).toUpperCase().trim();
    const existingCode = await Building.findOne({ code: normalizedCode });
    if (existingCode) {
      return res.status(400).json({
        success: false,
        message: 'Kode gedung sudah digunakan. Gunakan kode lain.'
      });
    }

    const now = new Date();
    const buildingData = {
      name: name.trim(),
      code: normalizedCode,
      roomCount: 0,
      lastEditedAt: now,
      lastEditedBy: req.user?.id || null,
      lastEditedByName: req.user?.displayName || req.user?.username || null,
      lastEditedByAdminId: req.user?.adminId || null,
      createdAt: now,
      updatedAt: now
    };
    if (description && description.trim()) {
      buildingData.description = description.trim();
    }

    const building = new Building(buildingData);
    await building.save();

    const io = req.app.get('socketio');
    await recordChangeHistory({
      io,
      entityType: 'building',
      entityId: building._id,
      action: 'create',
      isInitial: true,
      snapshot: buildBuildingSnapshot(building),
      editedAt: now,
      user: req.user,
    });

    if (io) {
      io.emit('building-updated', {
        action: 'created',
        buildingId: building._id.toString(),
        name: building.name,
        code: building.code || null,
        description: building.description || null,
        timestamp: new Date(),
      });
    }

    await building.populate('lastEditedBy', 'name username adminId');
    const createdFormatted = formatLastEdited(building, {
      includeAdminId: isSuperAdminReq(req),
    });
    createdFormatted.createdBy = createdFormatted.lastEditedBy || null;
    createdFormatted.hasBeenEdited = false;

    res.status(201).json({
      success: true,
      message: 'Gedung berhasil dibuat',
      data: createdFormatted
    });
  } catch (error) {
    console.error('Error creating building:', error);

    if (error.code === 11000) {
      const dupField = Object.keys(error.keyPattern || {})[0];
      return res.status(400).json({
        success: false,
        message: dupField === 'code'
          ? 'Kode gedung sudah digunakan. Gunakan kode lain.'
          : 'Data gedung sudah ada'
      });
    }

    res.status(500).json({
      success: false,
      message: 'Gagal membuat gedung. Silakan coba lagi.'
    });
  }
});

// PUT update building (admin only)
router.put('/:id', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const { name, code, description, expectedLastEditedAt } = req.body;
    const expected = parseExpectedLastEditedAt(expectedLastEditedAt);
    const includeAdminId = isSuperAdminReq(req);

    const building = await Building.findById(req.params.id).populate(
      'lastEditedBy',
      'name username adminId'
    );
    if (!building) {
      return res.status(404).json({
        success: false,
        message: 'Gedung tidak ditemukan'
      });
    }

    const oldName = building.name;
    const preEditSnapshot = buildBuildingSnapshot(building);
    const preEditLastEditedBy = building.lastEditedBy;
    const preEditLastEditedByName = building.lastEditedByName;
    const preEditLastEditedByAdminId = building.lastEditedByAdminId || null;

    if (code !== undefined && !String(code).trim()) {
      return res.status(400).json({
        success: false,
        message: 'Kode gedung wajib diisi'
      });
    }
    if (code === undefined && !building.code) {
      return res.status(400).json({
        success: false,
        message: 'Kode gedung wajib diisi'
      });
    }

    const nextName = name && name.trim() ? name.trim() : building.name;
    const normalizedCode = code !== undefined ? String(code).toUpperCase().trim() : building.code;
    const nextDescription =
      description !== undefined
        ? (description && String(description).trim() ? String(description).trim() : undefined)
        : building.description;

    const targetSnapshot = buildBuildingSnapshot({
      name: nextName,
      code: normalizedCode,
      description: nextDescription,
    });

    // Opsi A: bila hasil perubahan sudah sama persis dengan kondisi database saat ini,
    // anggap sukses tanpa menimpa lastEditedBy dan tanpa mencatat riwayat duplikat.
    if (snapshotsEqual(preEditSnapshot, targetSnapshot)) {
      const latestFormatted = await attachSingleAuditMetadata(
        formatLastEdited(building, { includeAdminId }),
        { entityType: 'building', includeAdminId }
      );
      return res.json({
        success: true,
        noChanges: true,
        message: 'Data gedung sudah sesuai dengan versi terbaru.',
        data: latestFormatted,
      });
    }

    // Fast-path optimistic lock: tolak jika admin lain sudah mengubah gedung ini
    if (
      expected.provided &&
      !expected.invalid &&
      !datesEqual(building.lastEditedAt, expected.value)
    ) {
      const latestFormatted = await attachSingleAuditMetadata(
        formatLastEdited(building, { includeAdminId }),
        { entityType: 'building', includeAdminId }
      );
      return res.status(409).json(
        buildConflictPayload({
          entityLabel: 'gedung',
          latestData: latestFormatted,
          editedBy: latestFormatted.lastEditedBy,
          editedAt: latestFormatted.lastEditedAt,
        })
      );
    }

    // Cek duplikat code jika berubah
    if (normalizedCode && normalizedCode !== building.code) {
      const existing = await Building.findOne({
        code: normalizedCode,
        _id: { $ne: building._id }
      });
      if (existing) {
        return res.status(400).json({
          success: false,
          message: 'Kode gedung sudah digunakan. Gunakan kode lain.'
        });
      }
    }

    await ensureInitialHistory({
      entityType: 'building',
      entityId: building._id,
      snapshot: preEditSnapshot,
      createdAt: building.createdAt,
      editedBy: preEditLastEditedBy,
      editedByName: preEditLastEditedByName,
      editedByAdminId:
        preEditLastEditedBy?.adminId || preEditLastEditedByAdminId || null,
    });

    const now = nextMonotonicEditDate(building.lastEditedAt);
    const lockFilter = {
      _id: building._id,
      ...buildLastEditedAtFilter(
        expected.provided && !expected.invalid ? expected.value : building.lastEditedAt
      ),
    };
    const updateOps = {
      $set: {
        name: nextName,
        code: normalizedCode,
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

    const updatedBuilding = await Building.findOneAndUpdate(lockFilter, updateOps, {
      new: true,
    }).populate('lastEditedBy', 'name username adminId');

    // Jika kalah race condition atomik (admin lain baru saja menyimpan di milidetik yang sama)
    if (!updatedBuilding) {
      const latestDoc = await Building.findById(req.params.id).populate(
        'lastEditedBy',
        'name username adminId'
      );
      if (!latestDoc) {
        return res.status(404).json({
          success: false,
          message: 'Gedung tidak ditemukan karena telah dihapus oleh admin lain',
        });
      }
      const latestFormatted = await attachSingleAuditMetadata(
        formatLastEdited(latestDoc, { includeAdminId }),
        { entityType: 'building', includeAdminId }
      );
      if (snapshotsEqual(buildBuildingSnapshot(latestDoc), targetSnapshot)) {
        return res.json({
          success: true,
          noChanges: true,
          message: 'Data gedung sudah sesuai dengan versi terbaru.',
          data: latestFormatted,
        });
      }
      return res.status(409).json(
        buildConflictPayload({
          entityLabel: 'gedung',
          latestData: latestFormatted,
          editedBy: latestFormatted.lastEditedBy,
          editedAt: latestFormatted.lastEditedAt,
        })
      );
    }

    await recordChangeHistory({
      io: req.app.get('socketio'),
      entityType: 'building',
      entityId: updatedBuilding._id,
      action: 'update',
      snapshot: buildBuildingSnapshot(updatedBuilding),
      editedAt: now,
      user: req.user,
    });

    // Sinkronkan buildingName di semua Room terkait saat nama berubah
    if (oldName !== updatedBuilding.name) {
      await Room.updateMany(
        { building: updatedBuilding._id },
        { $set: { buildingName: updatedBuilding.name } }
      );
    }

    // Broadcast real-time agar Dashboard, Room Detail, Kelola Gedung, dan Kelola Ruangan
    // langsung menampilkan perubahan gedung (nama, kode, deskripsi, audit) secara instan.
    const io = req.app.get('socketio');
    if (io) {
      io.emit('building-updated', {
        action: 'updated',
        buildingId: updatedBuilding._id.toString(),
        oldName,
        name: updatedBuilding.name,
        code: updatedBuilding.code || null,
        description: updatedBuilding.description || null,
        timestamp: new Date(),
      });
    }

    const updatedFormatted = await attachSingleAuditMetadata(
      formatLastEdited(updatedBuilding, { includeAdminId }),
      { entityType: 'building', includeAdminId }
    );

    res.json({
      success: true,
      message: 'Gedung berhasil diperbarui',
      data: updatedFormatted
    });
  } catch (error) {
    console.error('Error updating building:', error);

    if (error.code === 11000) {
      const dupField = Object.keys(error.keyPattern || {})[0];
      return res.status(400).json({
        success: false,
        message: dupField === 'code'
          ? 'Kode gedung sudah digunakan. Gunakan kode lain.'
          : 'Data gedung sudah ada'
      });
    }

    res.status(500).json({
      success: false,
      message: 'Gagal memperbarui gedung. Silakan coba lagi.'
    });
  }
});

// DELETE building (admin only)
router.delete('/:id', authMiddleware, adminMiddleware, async (req, res) => {
  try {
    const building = await Building.findById(req.params.id);
    if (!building) {
      return res.status(404).json({
        success: false,
        message: 'Gedung tidak ditemukan'
      });
    }

    // Cegah hapus gedung yang masih memiliki ruangan
    const roomCount = await Room.countDocuments({ building: building._id });
    if (roomCount > 0) {
      return res.status(400).json({
        success: false,
        message: `Gedung tidak dapat dihapus karena masih memiliki ${roomCount} ruangan`
      });
    }

    const deletedBuildingId = building._id.toString();
    const deletedBuildingName = building.name;
    await building.deleteOne();

    const io = req.app.get('socketio');
    await deleteEntityChangeHistory({
      io,
      entityType: 'building',
      entityId: building._id,
    });
    if (io) {
      io.emit('building-updated', {
        action: 'deleted',
        buildingId: deletedBuildingId,
        name: deletedBuildingName,
        timestamp: new Date(),
      });
    }

    res.json({
      success: true,
      message: 'Gedung berhasil dihapus'
    });
  } catch (error) {
    console.error('Error deleting building:', error);
    res.status(500).json({
      success: false,
      message: 'Gagal menghapus gedung. Silakan coba lagi.'
    });
  }
});

module.exports = router;