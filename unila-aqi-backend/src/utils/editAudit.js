/**
 * Resolves `lastEditedBy` into a plain display name string:
 * - Uses the populated User's latest `name` (falling back to `username`) when the account still exists.
 * - Falls back to `lastEditedByName` snapshot when the account has been deleted.
 * - Returns `null` for legacy records that have never been edited since audit tracking began.
 */
function formatLastEdited(doc) {
  if (!doc) return doc;
  const obj = typeof doc.toObject === 'function' ? doc.toObject() : { ...doc };
  let resolvedName = obj.lastEditedByName || null;
  if (obj.lastEditedBy && typeof obj.lastEditedBy === 'object') {
    const liveName =
      (typeof obj.lastEditedBy.name === 'string' && obj.lastEditedBy.name.trim()) ||
      (typeof obj.lastEditedBy.username === 'string' && obj.lastEditedBy.username.trim()) ||
      '';
    if (liveName) {
      resolvedName = liveName;
    }
  }
  obj.lastEditedBy = resolvedName;
  return obj;
}

module.exports = { formatLastEdited };
