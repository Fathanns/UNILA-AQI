// Format tampilan pengedit dari relasi User aktif atau fallback ke snapshot *ByName bila akun sudah dihapus.
// Lampirkan (adminId) hanya untuk Super Admin dan selalu hapus field mentah *ByAdminId dari respons.
function isSuperAdminReq(req) {
  return Boolean(req && req.user && req.user.role === 'super_admin');
}

function resolveEditorDisplay(editorRef, fallbackName, fallbackAdminId, includeAdminId) {
  let resolvedName =
    typeof fallbackName === 'string' && fallbackName.trim() ? fallbackName.trim() : null;
  let resolvedAdminId = null;

  if (editorRef && typeof editorRef === 'object') {
    const liveName =
      (typeof editorRef.name === 'string' && editorRef.name.trim()) ||
      (typeof editorRef.username === 'string' && editorRef.username.trim()) ||
      '';
    if (liveName) {
      resolvedName = liveName;
    }
    if (typeof editorRef.adminId === 'string' && editorRef.adminId.trim()) {
      resolvedAdminId = editorRef.adminId.trim();
    }
  } else if (typeof fallbackAdminId === 'string' && fallbackAdminId.trim()) {
    resolvedAdminId = fallbackAdminId.trim();
  }

  if (resolvedName && includeAdminId && resolvedAdminId) {
    return `${resolvedName} (${resolvedAdminId})`;
  }
  return resolvedName;
}

function formatLastEdited(doc, options = {}) {
  if (!doc) return doc;
  const includeAdminId = Boolean(options && options.includeAdminId);
  const obj = typeof doc.toObject === 'function' ? doc.toObject() : { ...doc };

  obj.lastEditedBy = resolveEditorDisplay(
    obj.lastEditedBy,
    obj.lastEditedByName,
    obj.lastEditedByAdminId,
    includeAdminId
  );

  delete obj.lastEditedByAdminId;
  return obj;
}

function formatChangeHistoryEntry(entry, options = {}) {
  if (!entry) return entry;
  const includeAdminId = Boolean(options && options.includeAdminId);
  const obj = typeof entry.toObject === 'function' ? entry.toObject() : { ...entry };

  const editedByDisplay = resolveEditorDisplay(
    obj.editedBy,
    obj.editedByName,
    obj.editedByAdminId,
    includeAdminId
  );

  return {
    id: obj._id ? obj._id.toString() : undefined,
    entityType: obj.entityType,
    entityId: obj.entityId ? obj.entityId.toString() : undefined,
    action: obj.action || 'update',
    editedAt: obj.editedAt,
    editedBy: editedByDisplay,
    snapshot: obj.snapshot || {},
  };
}

module.exports = {
  formatLastEdited,
  formatChangeHistoryEntry,
  resolveEditorDisplay,
  isSuperAdminReq,
};