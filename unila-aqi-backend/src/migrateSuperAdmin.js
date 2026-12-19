require('dotenv').config();
const mongoose = require('mongoose');
const User = require('./models/User');

const DB_NAME = process.env.MONGODB_DB_NAME || 'data';

async function migrateToSuperAdmin() {
  if (!process.env.MONGODB_URI) {
    console.error('❌ MONGODB_URI belum diset di file .env');
    process.exit(1);
  }

  const targetUsername = (process.argv[2] || '').trim();

  try {
    await mongoose.connect(process.env.MONGODB_URI, {
      dbName: DB_NAME,
      serverSelectionTimeoutMS: 15000,
    });
    console.log(`✅ Terhubung ke MongoDB (database: ${mongoose.connection.db.databaseName})`);

    const existingSuperAdmin = await User.findOne({ role: 'super_admin' });
    if (existingSuperAdmin) {
      console.log(
        `ℹ️  Super Admin sudah ada: username="${existingSuperAdmin.username}", email="${existingSuperAdmin.email || '-'}"`
      );
      console.log('   Tidak ada perubahan yang dilakukan.');
      return;
    }

    const query = targetUsername
      ? { username: targetUsername, role: 'admin' }
      : { role: 'admin' };

    const adminUser = await User.findOne(query).sort({ createdAt: 1 });
    if (!adminUser) {
      console.error(
        targetUsername
          ? `❌ Akun admin dengan username "${targetUsername}" tidak ditemukan.`
          : '❌ Tidak ditemukan akun dengan role "admin" untuk dimigrasi.'
      );
      process.exitCode = 1;
      return;
    }

    adminUser.role = 'super_admin';
    await adminUser.save();

    console.log('═══════════════════════════════════════════════════════');
    console.log('✅ Migrasi Super Admin berhasil!');
    console.log(`   Username : ${adminUser.username}`);
    console.log(`   Email    : ${adminUser.email || '-'}`);
    console.log(`   Role     : ${adminUser.role}`);
    console.log('═══════════════════════════════════════════════════════');
  } catch (error) {
    console.error('❌ Gagal menjalankan migrasi:', error.message);
    process.exitCode = 1;
  } finally {
    await mongoose.disconnect();
  }
}

migrateToSuperAdmin();
