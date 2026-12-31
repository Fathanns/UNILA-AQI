const ChangeHistory = require('../models/ChangeHistory');
const { formatChangeHistoryEntry, resolveEditorDisplay } = require('./editAudit');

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

function _inferLegacyHasBeenEdited(item) {
  if (!item || !item.lastEditedAt || !item.createdAt) return false;
  const editedMs = new Date(item.lastEditedAt).getTime();
  const createdMs = new Date(item.createdAt).getTime();
  if (Number.isNaN(editedMs) || Number.isNaN(createdMs)) return false;
  return Math.abs(editedMs - createdMs) > 2000;
}

/**
 * Melampirkan `createdBy` dan `hasBeenEdited` pada daftar dokumen yang sudah
 * diformat dengan `formatLastEdited`, tanpa menambah field baru di ERD/MongoDB.
 * Sumber kebenaran berasal dari koleksi `ChangeHistory`.
 */
async function attachAuditMetadata(formattedDocs, { entityType, includeAdminId = false }) {
  if (!Array.isArray(formattedDocs) || formattedDocs.length === 0) {
    return formattedDocs;
  }

  const ids = formattedDocs
    .map((doc) => (doc && (doc._id || doc.id)) || null)
    .filter(Boolean);

  if (ids.length === 0) {
    return formattedDocs;
  }

  const historyEntries = await ChangeHistory.find({
    entityType,
    entityId: { $in: ids },
  })
    .populate('editedBy', 'name username adminId')
    .select('entityId action isInitial editedAt editedBy editedByName editedByAdminId')
    .sort({ editedAt: 1, _id: 1 })
    .lean();

  const entriesByEntityId = new Map();
  for (const entry of historyEntries) {
    const key = entry.entityId ? entry.entityId.toString() : null;
    if (!key) continue;
    if (!entriesByEntityId.has(key)) {
      entriesByEntityId.set(key, []);
    }
    entriesByEntityId.get(key).push(entry);
  }

  return formattedDocs.map((item) => {
    if (!item) return item;
    const key = (item._id || item.id) ? (item._id || item.id).toString() : null;
    const entries = key ? (entriesByEntityId.get(key) || []) : [];

    const initialEntry =
      entries.find((e) => e.isInitial === true || e.action === 'create') ||
      entries[0] ||
      null;
    const hasUpdateEntry = entries.some((e) => e.action === 'update');

    let hasBeenEdited;
    if (hasUpdateEntry) {
      hasBeenEdited = true;
    } else if (initialEntry) {
      hasBeenEdited = false;
    } else {
      hasBeenEdited = _inferLegacyHasBeenEdited(item);
    }

    const createdBy = initialEntry
      ? resolveEditorDisplay(
          initialEntry.editedBy,
          initialEntry.editedByName,
          initialEntry.editedByAdminId,
          includeAdminId
        )
      : (item.lastEditedBy || null);

    item.createdBy = createdBy;
    item.hasBeenEdited = hasBeenEdited;
    return item;
  });
}

async function attachSingleAuditMetadata(formattedDoc, { entityType, includeAdminId = false }) {
  if (!formattedDoc) return formattedDoc;
  const [enriched] = await attachAuditMetadata([formattedDoc], {
    entityType,
    includeAdminId,
  });
  return enriched;
}

/**
 * Mengambil pasangan metadata audit untuk broadcast Socket.IO (admin vs super_admin)
 * dalam satu query ringan ke `ChangeHistory`.
 */
async function resolveAuditBroadcastFields(
  entityType,
  doc,
  adminFormatted = null,
  superAdminFormatted = null
) {
  const fallbackHasBeenEdited = _inferLegacyHasBeenEdited(doc);
  const fallbackAdmin = adminFormatted?.lastEditedBy || null;
  const fallbackSuperAdmin = superAdminFormatted?.lastEditedBy || null;

  const entityId = doc && (doc._id || doc.id);
  if (!entityId) {
    return {
      hasBeenEdited: fallbackHasBeenEdited,
      createdByAdmin: fallbackAdmin,
      createdBySuperAdmin: fallbackSuperAdmin,
    };
  }

  const entries = await ChangeHistory.find({ entityType, entityId })
    .populate('editedBy', 'name username adminId')
    .select('action isInitial editedAt editedBy editedByName editedByAdminId')
    .sort({ editedAt: 1, _id: 1 })
    .lean();

  const initialEntry =
    entries.find((e) => e.isInitial === true || e.action === 'create') ||
    entries[0] ||
    null;
  const hasUpdateEntry = entries.some((e) => e.action === 'update');

  let hasBeenEdited;
  if (hasUpdateEntry) {
    hasBeenEdited = true;
  } else if (initialEntry) {
    hasBeenEdited = false;
  } else {
    hasBeenEdited = fallbackHasBeenEdited;
  }

  const createdByAdmin = initialEntry
    ? resolveEditorDisplay(
        initialEntry.editedBy,
        initialEntry.editedByName,
        initialEntry.editedByAdminId,
        false
      )
    : fallbackAdmin;

  const createdBySuperAdmin = initialEntry
    ? resolveEditorDisplay(
        initialEntry.editedBy,
        initialEntry.editedByName,
        initialEntry.editedByAdminId,
        true
      )
    : fallbackSuperAdmin;

  return {
    hasBeenEdited,
    createdByAdmin,
    createdBySuperAdmin,
  };
}

module.exports = {
  buildBuildingSnapshot,
  buildRoomSnapshot,
  buildIoTDeviceSnapshot,
  ensureInitialHistory,
  recordChangeHistory,
  getFormattedChangeHistory,
  deleteEntityChangeHistory,
  attachAuditMetadata,
  attachSingleAuditMetadata,
  resolveAuditBroadcastFields,
};