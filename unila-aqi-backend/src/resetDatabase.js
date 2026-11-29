const mongoose = require('mongoose');
const { clearSampleData } = require('./utils/seedData');
const User = require('./models/User');
const Building = require('./models/Building');
const Room = require('./models/Room');
const IoTDevice = require('./models/IoTDevice');
const SensorData = require('./models/SensorData');
const { hashPassword } = require('./utils/auth');
require('dotenv').config();

const DB_NAME = process.env.MONGODB_DB_NAME || 'data';

async function resetDatabase() {
  try {
    console.log('🔄 Resetting database...');

    await mongoose.connect(process.env.MONGODB_URI, {
      dbName: DB_NAME,
    });

    console.log('✅ Connected to MongoDB Atlas');
    console.log(`📊 Database: ${mongoose.connection.db.databaseName}`);

    // Hapus seluruh data operasional (SensorData, Room, Building, IoTDevice)
    // tanpa mengisi ulang data dummy.
    console.log('🗑️  Menghapus seluruh data (SensorData, Room, Building, IoTDevice)...');
    const clearResult = await clearSampleData();
    if (!clearResult.success) {
      throw new Error(clearResult.message || 'Gagal menghapus data');
    }

    // Pastikan akun admin tetap tersedia agar tetap bisa login ke aplikasi
    console.log('👤 Memeriksa akun admin...');
    const adminExists = await User.findOne({ role: 'admin' });

    if (!adminExists) {
      const hashedPassword = await hashPassword('admin123');
      const admin = new User({
        username: 'admin',
        password: hashedPassword,
        email: 'admin@unila-aqi.ac.id',
        role: 'admin',
      });

      await admin.save();
      console.log('✅ Admin default dibuat');
      console.log('👤 Username: admin');
      console.log('🔑 Password: admin123');
    } else {
      console.log(`✅ Akun admin dipertahankan (${adminExists.username})`);
    }

    const [buildingCount, roomCount, deviceCount, sensorDataCount, userCount] =
      await Promise.all([
        Building.countDocuments(),
        Room.countDocuments(),
        IoTDevice.countDocuments(),
        SensorData.countDocuments(),
        User.countDocuments(),
      ]);

    console.log('\n🎉 Database berhasil direset (kosong tanpa data dummy)!');
    console.log('\n📊 Database Statistics:');
    console.log(`🏢 Buildings   : ${buildingCount}`);
    console.log(`🚪 Rooms       : ${roomCount}`);
    console.log(`📡 IoT Devices : ${deviceCount}`);
    console.log(`📈 SensorData  : ${sensorDataCount}`);
    console.log(`👤 Users       : ${userCount}`);

    await mongoose.disconnect();
    process.exit(0);
  } catch (error) {
    console.error('❌ Error resetting database:', error.message);
    console.error('Stack:', error.stack);

    const uri = process.env.MONGODB_URI || '';
    const maskedUri = uri.replace(/:[^:@]*@/, ':****@');
    console.error('Connection string:', maskedUri);

    process.exit(1);
  }
}

resetDatabase();