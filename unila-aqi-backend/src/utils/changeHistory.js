const ChangeHistory = require('../models/ChangeHistory');
const { formatChangeHistoryEntry } = require('./editAudit');

function buildBuildingSnapshot(building) {
  return {
    name: building.name || '',
    code: building.code && String(building.code).trim() ? String(building.code).trim() : null,
    description:
      building.description && String(building.description).trim()
        ? String(building.description).trim()
        : null,
  };
}

function buildRoomSnapshot(room, iotDeviceName = null) {
  return {
    name: room.name || '',
    buildingName: room.buildingName || '',
    iotDeviceName:
      iotDeviceName && String(iotDeviceName).trim() ? String(iotDeviceName).trim() : null,
    isVisibleOnDashboard: room.isVisibleOnDashboard !== false,
  };
}

function buildIoTDeviceSnapshot(device) {
  return {
    name: device.name || '',
    description:
      device.description && String(device.description).trim()
        ? String(device.description).trim()
        : null,
    apiEndpoint: device.apiEndpoint || '',
  };
}

function emitChangeHistoryUpdated(io, { entityType, entityId, action }) {
  if (!io || !entityType || !entityId) return;
  io.to('admins').emit('change-history-updated', {
    entityType,
    entityId: entityId.toString(),
    action,
    timestamp: new Date().toISOString(),
  });
}

/**
 * Ensures legacy entities (created before ChangeHistory existed) have an initial
 * baseline entry anchored to their original `createdAt` timestamp and current state.
 */
async function ensureInitialHistory({
  entityType,
  entityId,
  snapshot,
  createdAt,
  editedBy = null,
  editedByName = null,
  editedByAdminId = null,
}) {
  if (!entityType || !entityId) return;

  const existingCount = await ChangeHistory.countDocuments({ entityType, entityId });
  if (existingCount > 0) return;

  let editorObjectId = null;
  let resolvedName = editedByName || null;
  let resolvedAdminId = editedByAdminId || null;

  if (editedBy && typeof editedBy === 'object' && editedBy._id) {
    editorObjectId = editedBy._id;
    if (!resolvedName) {
      resolvedName =
        (typeof editedBy.name === 'string' && editedBy.name.trim()) ||
        (typeof editedBy.username === 'string' && editedBy.username.trim()) ||
        null;
    }
    if (!resolvedAdminId && typeof editedBy.adminId === 'string' && editedBy.adminId.trim()) {
      resolvedAdminId = editedBy.adminId.trim();
    }
  } else if (editedBy) {
    editorObjectId = editedBy;
  }

  try {
    await ChangeHistory.create({
      entityType,
      entityId,
      action: 'create',
      isInitial: true,
      snapshot,
      editedAt: createdAt || new Date(),
      editedBy: editorObjectId,
      editedByName: resolvedName,
      editedByAdminId: resolvedAdminId,
    });
  } catch (err) {
    // Abaikan duplicate key (11000) bila dua request paralel men-seed data awal bersamaan
    if (err && err.code === 11000) return;
    throw err;
  }
}

async function recordChangeHistory({
  io = null,
  entityType,
  entityId,
  action = 'update',
  isInitial = false,
  snapshot,
  editedAt = new Date(),
  user = null,
}) {
  const entry = await ChangeHistory.create({
    entityType,
    entityId,
    action,
    isInitial: Boolean(isInitial),
    snapshot,
    editedAt,
    editedBy: user?.id || null,
    editedByName: user?.displayName || user?.username || null,
    editedByAdminId:
      typeof user?.adminId === 'string' && user.adminId.trim() ? user.adminId.trim() : null,
  });

  emitChangeHistoryUpdated(io, { entityType, entityId, action });
  return entry;
}

async function getFormattedChangeHistory({ entityType, entityId, includeAdminId = false }) {
  const entries = await ChangeHistory.find({ entityType, entityId })
    .populate('editedBy', 'name username adminId')
    .sort({ editedAt: -1, _id: -1 });

  return entries.map((entry) =>
    formatChangeHistoryEntry(entry, { includeAdminId })
  );
}

async function deleteEntityChangeHistory({ io = null, entityType, entityId }) {
  const result = await ChangeHistory.deleteMany({ entityType, entityId });
  emitChangeHistoryUpdated(io, { entityType, entityId, action: 'deleted' });
  return result;
}

module.exports = {
  buildBuildingSnapshot,
  buildRoomSnapshot,
  buildIoTDeviceSnapshot,
  ensureInitialHistory,
  recordChangeHistory,
  getFormattedChangeHistory,
  deleteEntityChangeHistory,
};