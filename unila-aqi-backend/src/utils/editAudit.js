/**
 * Resolves `lastEditedBy` into a display string:
 * - Uses the populated User's latest `name` (falling back to `username`) when the account still exists.
 * - Falls back to `lastEditedByName` snapshot when the account has been deleted.
 * - When `includeAdminId` is true (Super Admin only) and the editor has an `adminId`
 *   (from populated User or `lastEditedByAdminId` snapshot), appends ` (adminId)`.
 * - Always strips raw `lastEditedByAdminId` from the returned object so regular admins never see it.
 */
function isSuperAdminReq(req) {
  return Boolean(req && req.user && req.user.role === 'super_admin');
}

function formatLastEdited(doc, options = {}) {
  if (!doc) return doc;
  const includeAdminId = Boolean(options && options.includeAdminId);
  const obj = typeof doc.toObject === 'function' ? doc.toObject() : { ...doc };

  let resolvedName = obj.lastEditedByName || null;
  let resolvedAdminId = null;

  if (obj.lastEditedBy && typeof obj.lastEditedBy === 'object') {
    const liveName =
      (typeof obj.lastEditedBy.name === 'string' && obj.lastEditedBy.name.trim()) ||
      (typeof obj.lastEditedBy.username === 'string' && obj.lastEditedBy.username.trim()) ||
      '';
    if (liveName) {
      resolvedName = liveName;
    }
    if (typeof obj.lastEditedBy.adminId === 'string' && obj.lastEditedBy.adminId.trim()) {
      resolvedAdminId = obj.lastEditedBy.adminId;
    }
  } else if (typeof obj.lastEditedByAdminId === 'string' && obj.lastEditedByAdminId.trim()) {
    resolvedAdminId = obj.lastEditedByAdminId;
  }

  delete obj.lastEditedByAdminId;

  if (resolvedName && includeAdminId && resolvedAdminId) {
    obj.lastEditedBy = `${resolvedName} (${resolvedAdminId})`;
  } else {
    obj.lastEditedBy = resolvedName;
  }

  return obj;
}

module.exports = { formatLastEdited, isSuperAdminReq };