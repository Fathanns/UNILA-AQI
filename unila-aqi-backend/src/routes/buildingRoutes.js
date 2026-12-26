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
const memoryCache = require('../utils/memoryCache');
const {
  buildBuildingSnapshot,
  ensureInitialHistory,
  recordChangeHistory,
  getFormattedChangeHistory,
  deleteEntityChangeHistory,
} = require('../utils/changeHistory');

// GET all buildings (public)
router.get('/', optionalAdminMiddleware, async (req, res) => {
  try {
    const includeAdminId = isSuperAdminReq(req);
    const buildings = await Building.find()
      .populate('lastEditedBy', 'name username adminId')
      .sort({ name: 1 });

    res.json({
      success: true,
      count: buildings.length,
      data: buildings.map((item) => formatLastEdited(item, { includeAdminId }))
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

    res.json({
      success: true,
      data: formatLastEdited(building, { includeAdminId })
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
    res.status(201).json({
      success: true,
      message: 'Gedung berhasil dibuat',
      data: formatLastEdited(building, { includeAdminId: isSuperAdminReq(req) })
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
    const { name, code, description } = req.body;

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

    const normalizedCode = code !== undefined ? String(code).toUpperCase().trim() : null;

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

    if (name && name.trim()) building.name = name.trim();
    if (normalizedCode) building.code = normalizedCode;

    if (description !== undefined) {
      building.description = description && description.trim()
        ? description.trim()
        : undefined;
    }
    const now = new Date();
    building.updatedAt = now;
    building.lastEditedAt = now;
    building.lastEditedBy = req.user?.id || null;
    building.lastEditedByName = req.user?.displayName || req.user?.username || null;
    building.lastEditedByAdminId = req.user?.adminId || null;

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

    await building.save();

    await recordChangeHistory({
      io: req.app.get('socketio'),
      entityType: 'building',
      entityId: building._id,
      action: 'update',
      snapshot: buildBuildingSnapshot(building),
      editedAt: now,
      user: req.user,
    });

    // Sinkronkan buildingName di semua Room terkait saat nama berubah
    if (oldName !== building.name) {
      await Room.updateMany(
        { building: building._id },
        { $set: { buildingName: building.name } }
      );
    }

    // Broadcast real-time agar Dashboard, Room Detail, Kelola Gedung, dan Kelola Ruangan
    // langsung menampilkan perubahan gedung (nama, kode, deskripsi, audit) secara instan.
    const io = req.app.get('socketio');
    if (io) {
      io.emit('building-updated', {
        action: 'updated',
        buildingId: building._id.toString(),
        oldName,
        name: building.name,
        code: building.code || null,
        description: building.description || null,
        timestamp: new Date(),
      });
    }

    memoryCache.invalidate('rooms:public');
    await building.populate('lastEditedBy', 'name username adminId');
    res.json({
      success: true,
      message: 'Gedung berhasil diperbarui',
      data: formatLastEdited(building, { includeAdminId: isSuperAdminReq(req) })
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

    memoryCache.invalidate('rooms:public');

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