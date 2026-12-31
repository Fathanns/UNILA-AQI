/**
 * Migrasi satu-kali (idempoten) untuk mengisi metadata pembuat awal ("Dibuat oleh")
 * pada Gedung (Building), Ruangan (Room), Device IoT (IoTDevice), beserta entri
 * awal di koleksi ChangeHistory yang saat ini masih kosong ("-"), menggunakan
 * akun Super Admin yang terdaftar di database.
 *
 * Cara pakai (dari folder unila-aqi-backend):
 *   node src/scripts/migrateAuditCreator.js --dry-run
 *   node src/scripts/migrateAuditCreator.js
 *   node src/scripts/migrateAuditCreator.js --username=admin
 */

const path = require('path');
require('dotenv').config({ path: path.resolve(__dirname, '../../.env') });

const mongoose = require('mongoose');
const User = require('../models/User');
const Building = require('../models/Building');
const Room = require('../models/Room');
const IoTDevice = require('../models/IoTDevice');
const ChangeHistory = require('../models/ChangeHistory');
const {
  buildBuildingSnapshot,
  buildRoomSnapshot,
  buildIoTDeviceSnapshot,
} = require('../utils/changeHistory');

const DB_NAME = process.env.MONGODB_DB_NAME || 'data';

function parseArgs(argv) {
  const args = {
    dryRun: false,
    username: null,
    adminId: null,
  };

  for (const arg of argv.slice(2)) {
    if (arg === '--dry-run') {
      args.dryRun = true;
    } else if (arg.startsWith('--username=')) {
      args.username = arg.slice('--username='.length).trim() || null;
    } else if (arg.startsWith('--admin-id=')) {
      args.adminId = arg.slice('--admin-id='.length).trim() || null;
    }
  }

  return args;
}

function hasUsableEditor(editorId, editorName, validUserIds) {
  if (typeof editorName === 'string' && editorName.trim().length > 0) {
    return true;
  }
  if (editorId && validUserIds.has(editorId.toString())) {
    return true;
  }
  return false;
}

async function resolveTargetSuperAdmin({ username, adminId }) {
  if (username) {
    const user = await User.findOne({ username, role: 'super_admin' }).lean();
    if (!user) {
      throw new Error(`Akun super_admin dengan username "${username}" tidak ditemukan.`);
    }
    return user;
  }

  if (adminId) {
    const user = await User.findOne({ adminId, role: 'super_admin' }).lean();
    if (!user) {
      throw new Error(`Akun super_admin dengan adminId "${adminId}" tidak ditemukan.`);
    }
    return user;
  }

  const activeSuperAdmin = await User.findOne({
    role: 'super_admin',
    isActive: { $ne: false },
  })
    .sort({ createdAt: 1, _id: 1 })
    .lean();

  if (activeSuperAdmin) return activeSuperAdmin;

  const anySuperAdmin = await User.findOne({ role: 'super_admin' })
    .sort({ createdAt: 1, _id: 1 })
    .lean();

  if (!anySuperAdmin) {
    throw new Error('Tidak ada akun dengan role "super_admin" di database.');
  }

  return anySuperAdmin;
}

async function migrateEntityCollection({
  Model,
  entityType,
  label,
  buildSnapshot,
  superAdmin,
  validUserIds,
  dryRun,
}) {
  const docs = await Model.find({}).sort({ createdAt: 1, _id: 1 }).lean();
  const stats = {
    total: docs.length,
    initialCreated: 0,
    initialUpdated: 0,
    docBackfilled: 0,
    skipped: 0,
  };

  if (docs.length === 0) return stats;

  const ids = docs.map((d) => d._id);
  const existingHistories = await ChangeHistory.find({
    entityType,
    entityId: { $in: ids },
  })
    .sort({ editedAt: 1, _id: 1 })
    .lean();

  const historyByEntityId = new Map();
  for (const h of existingHistories) {
    const key = h.entityId.toString();
    if (!historyByEntityId.has(key)) {
      historyByEntityId.set(key, []);
    }
    historyByEntityId.get(key).push(h);
  }

  const superAdminName =
    (typeof superAdmin.name === 'string' && superAdmin.name.trim()) ||
    superAdmin.username;
  const superAdminCode =
    typeof superAdmin.adminId === 'string' && superAdmin.adminId.trim()
      ? superAdmin.adminId.trim()
      : null;

  for (const doc of docs) {
    const key = doc._id.toString();
    const entries = historyByEntityId.get(key) || [];
    const initialEntry =
      entries.find((e) => e.isInitial === true || e.action === 'create') || null;

    let touched = false;

    // 1) Pastikan dokumen memiliki entri ChangeHistory awal dengan pembuat valid
    if (!initialEntry) {
      const docHasEditor = hasUsableEditor(
        doc.lastEditedBy,
        doc.lastEditedByName,
        validUserIds
      );
      const creatorId = docHasEditor ? (doc.lastEditedBy || null) : superAdmin._id;
      const creatorName = docHasEditor
        ? (doc.lastEditedByName || null)
        : superAdminName;
      const creatorAdminId = docHasEditor
        ? (doc.lastEditedByAdminId || null)
        : superAdminCode;

      if (!dryRun) {
        try {
          await ChangeHistory.create({
            entityType,
            entityId: doc._id,
            action: 'create',
            isInitial: true,
            snapshot: buildSnapshot(doc),
            editedAt: doc.createdAt || new Date(),
            editedBy: creatorId,
            editedByName: creatorName,
            editedByAdminId: creatorAdminId,
          });
        } catch (err) {
          if (!err || err.code !== 11000) throw err;
        }
      }
      stats.initialCreated += 1;
      touched = true;
    } else if (
      !hasUsableEditor(
        initialEntry.editedBy,
        initialEntry.editedByName,
        validUserIds
      )
    ) {
      if (!dryRun) {
        await ChangeHistory.updateOne(
          { _id: initialEntry._id },
          {
            $set: {
              editedBy: superAdmin._id,
              editedByName: superAdminName,
              editedByAdminId: superAdminCode,
            },
          }
        );
      }
      stats.initialUpdated += 1;
      touched = true;
    }

    // 2) Backfill field lastEditedBy* pada dokumen utama hanya jika masih kosong,
    //    tanpa mengubah lastEditedAt yang sudah ada agar status hasBeenEdited tetap akurat.
    if (!hasUsableEditor(doc.lastEditedBy, doc.lastEditedByName, validUserIds)) {
      const setPayload = {
        lastEditedBy: superAdmin._id,
        lastEditedByName: superAdminName,
        lastEditedByAdminId: superAdminCode,
      };
      if (!doc.lastEditedAt) {
        setPayload.lastEditedAt = doc.createdAt || new Date();
      }

      if (!dryRun) {
        await Model.updateOne({ _id: doc._id }, { $set: setPayload });
      }
      stats.docBackfilled += 1;
      touched = true;
    }

    if (!touched) {
      stats.skipped += 1;
    }
  }

  console.log(
    `• ${label.padEnd(10)} | total: ${stats.total} | history awal dibuat: ${stats.initialCreated} | history awal diisi: ${stats.initialUpdated} | dokumen dibackfill: ${stats.docBackfilled} | sudah lengkap: ${stats.skipped}`
  );
  return stats;
}

async function run() {
  if (!process.env.MONGODB_URI) {
    console.error('❌ MONGODB_URI tidak ditemukan di file .env');
    process.exit(1);
  }

  const args = parseArgs(process.argv);

  await mongoose.connect(process.env.MONGODB_URI, {
    dbName: DB_NAME,
    serverSelectionTimeoutMS: 15000,
    family: 4,
  });

  try {
    console.log(`✅ Terhubung ke MongoDB (database: ${mongoose.connection.db.databaseName})`);
    if (args.dryRun) {
      console.log('🧪 Mode DRY-RUN aktif: tidak ada data yang ditulis ke database.\n');
    }

    const superAdmin = await resolveTargetSuperAdmin(args);
    const displayLabel =
      (superAdmin.name && superAdmin.name.trim()) || superAdmin.username;
    const adminIdSuffix = superAdmin.adminId ? ` (${superAdmin.adminId})` : '';
    console.log(
      `👤 Super Admin target: ${displayLabel}${adminIdSuffix} [username: ${superAdmin.username}]\n`
    );

    const allUsers = await User.find({}, '_id').lean();
    const validUserIds = new Set(allUsers.map((u) => u._id.toString()));

    const allDevices = await IoTDevice.find({}, '_id name').lean();
    const deviceNameById = new Map(
      allDevices.map((d) => [d._id.toString(), d.name])
    );

    await migrateEntityCollection({
      Model: Building,
      entityType: 'building',
      label: 'Building',
      buildSnapshot: (doc) => buildBuildingSnapshot(doc),
      superAdmin,
      validUserIds,
      dryRun: args.dryRun,
    });

    await migrateEntityCollection({
      Model: Room,
      entityType: 'room',
      label: 'Room',
      buildSnapshot: (doc) => {
        const deviceId = doc.iotDeviceId ? doc.iotDeviceId.toString() : null;
        const deviceName = deviceId ? (deviceNameById.get(deviceId) ?? null) : null;
        return buildRoomSnapshot(doc, deviceName);
      },
      superAdmin,
      validUserIds,
      dryRun: args.dryRun,
    });

    await migrateEntityCollection({
      Model: IoTDevice,
      entityType: 'iot_device',
      label: 'IoTDevice',
      buildSnapshot: (doc) => buildIoTDeviceSnapshot(doc),
      superAdmin,
      validUserIds,
      dryRun: args.dryRun,
    });

    console.log(
      args.dryRun
        ? '\n✅ Dry-run selesai. Jalankan ulang tanpa --dry-run untuk menerapkan migrasi.'
        : '\n✅ Migrasi selesai diterapkan.'
    );
  } finally {
    await mongoose.disconnect();
  }
}

run().catch((err) => {
  console.error('❌ Migrasi gagal:', err.message);
  mongoose.disconnect().finally(() => process.exit(1));
});