/**
 * Utilitas pengaman edit bersamaan (optimistic locking tanpa menambah field ERD).
 *
 * - Untuk Building, Room, dan IoTDevice: memanfaatkan field `lastEditedAt` yang
 *   sudah ada pada skema MongoDB (tidak pernah diubah oleh push/probe IoT).
 * - Untuk User (Kelola Admin): memanfaatkan compare-and-swap atas nilai awal
 *   field (name, adminId, username, email, role, isActive) beserta tokenVersion.
 */

function nextMonotonicEditDate(previousDate) {
  const nowMs = Date.now();
  const prevMs = previousDate ? new Date(previousDate).getTime() : 0;
  if (!Number.isFinite(prevMs) || prevMs <= 0) {
    return new Date(nowMs);
  }
  return new Date(Math.max(nowMs, prevMs + 1));
}

function parseExpectedLastEditedAt(rawValue) {
  if (rawValue === undefined) {
    return { provided: false, invalid: false, value: null };
  }
  if (rawValue === null || rawValue === '') {
    return { provided: true, invalid: false, value: null };
  }
  const parsed = new Date(rawValue);
  if (Number.isNaN(parsed.getTime())) {
    return { provided: true, invalid: true, value: null };
  }
  return { provided: true, invalid: false, value: parsed };
}

function datesEqual(a, b) {
  const aMs = a ? new Date(a).getTime() : null;
  const bMs = b ? new Date(b).getTime() : null;
  if (aMs === null && bMs === null) return true;
  if (aMs === null || bMs === null) return false;
  return aMs === bMs;
}

function buildLastEditedAtFilter(expectedDate) {
  if (!expectedDate) {
    return {
      $or: [{ lastEditedAt: null }, { lastEditedAt: { $exists: false } }],
    };
  }
  return { lastEditedAt: new Date(expectedDate) };
}

function snapshotsEqual(a, b) {
  if (a === b) return true;
  if (!a || !b || typeof a !== 'object' || typeof b !== 'object') {
    return false;
  }
  const keysA = Object.keys(a);
  const keysB = Object.keys(b);
  if (keysA.length !== keysB.length) return false;
  for (const key of keysA) {
    if (!Object.prototype.hasOwnProperty.call(b, key)) return false;
    if (a[key] !== b[key]) return false;
  }
  return true;
}

function buildConflictPayload({ entityLabel, latestData, editedBy = null, editedAt = null }) {
  const cleanEditor =
    typeof editedBy === 'string' && editedBy.trim() ? editedBy.trim() : null;
  const isoEditedAt =
    editedAt && !Number.isNaN(new Date(editedAt).getTime())
      ? new Date(editedAt).toISOString()
      : null;

  return {
    success: false,
    code: 'CONCURRENT_EDIT_CONFLICT',
    message: cleanEditor
      ? `Data ${entityLabel} baru saja diubah oleh ${cleanEditor}. Muat ulang data terbaru sebelum menyimpan perubahan.`
      : `Data ${entityLabel} baru saja diubah oleh admin lain. Muat ulang data terbaru sebelum menyimpan perubahan.`,
    editedBy: cleanEditor,
    editedAt: isoEditedAt,
    latestData: latestData || null,
  };
}

module.exports = {
  nextMonotonicEditDate,
  parseExpectedLastEditedAt,
  datesEqual,
  buildLastEditedAtFilter,
  snapshotsEqual,
  buildConflictPayload,
};
