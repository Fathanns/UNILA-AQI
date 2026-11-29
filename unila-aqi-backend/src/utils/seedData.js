const Building = require('../models/Building');
const Room = require('../models/Room');
const IoTDevice = require('../models/IoTDevice');
const SensorData = require('../models/SensorData');

const sampleBuildings = [
  {
    name: 'Gedung H',
    code: 'H',
    description: 'Gedung Fakultas Teknik'
  },
  {
    name: 'Gedung M',
    code: 'M',
    description: 'Gedung Fakultas MIPA'
  },
  {
    name: 'Gedung A',
    code: 'A',
    description: 'Gedung Administrasi'
  },
  {
    name: 'Perpustakaan Pusat',
    code: 'LIB',
    description: 'Perpustakaan Universitas'
  }
];

const sampleRooms = [
  // Gedung H
  { name: 'H101', buildingCode: 'H' },
  { name: 'H102', buildingCode: 'H' },
  { name: 'H201', buildingCode: 'H' },
  { name: 'Lab Komputer H', buildingCode: 'H' },
  
  // Gedung M
  { name: 'M101', buildingCode: 'M' },
  { name: 'M102', buildingCode: 'M' },
  { name: 'Lab Kimia M', buildingCode: 'M' },
  
  // Gedung A
  { name: 'A101', buildingCode: 'A' },
  { name: 'Ruang Rapat A', buildingCode: 'A' },
  
  // Perpustakaan
  { name: 'Lobi Perpustakaan', buildingCode: 'LIB' },
  { name: 'Ruang Baca', buildingCode: 'LIB' }
];

const seedSampleData = async () => {
  try {
    console.log('🌱 Seeding sample data...');

    const buildings = {};
    
    for (const buildingData of sampleBuildings) {
      try {
        const existingBuilding = await Building.findOne({ code: buildingData.code });
        
        if (existingBuilding) {
          console.log(`⏩ Building ${buildingData.code} already exists, skipping`);
          buildings[buildingData.code] = existingBuilding;
          continue;
        }

        const result = await Building.collection.insertOne({
          ...buildingData,
          roomCount: 0,
          createdAt: new Date(),
          updatedAt: new Date()
        });
        
        const building = await Building.findById(result.insertedId);
        buildings[buildingData.code] = building;
        console.log(`✅ Created building: ${building.name} (${building.code})`);
      } catch (error) {
        console.error(`❌ Error creating building ${buildingData.code}:`, error.message);
      }
    }

    let roomCount = 0;
    for (const roomData of sampleRooms) {
      try {
        const building = buildings[roomData.buildingCode];
        if (building) {
          const existingRoom = await Room.findOne({ 
            name: roomData.name, 
            building: building._id 
          });
          
          if (existingRoom) {
            console.log(`⏩ Room ${roomData.name} already exists, skipping`);
            continue;
          }

          await Room.collection.insertOne({
            name: roomData.name,
            building: building._id,
            buildingName: building.name,
            iotDeviceId: null,
            currentAQI: null,
            currentData: {
              pm25: null,
              pm10: null,
              co: null,
              so2: null,
              o3: null,
              no2: null,
              temperature: null,
              humidity: null,
              updatedAt: new Date()
            },
            demoMode: false,
            createdAt: new Date(),
            updatedAt: new Date()
          });
          
          await Building.collection.updateOne(
            { _id: building._id },
            { $inc: { roomCount: 1 } }
          );
          
          roomCount++;
          console.log(`✅ Created room: ${roomData.name} in ${building.name}`);
        }
      } catch (error) {
        console.error(`❌ Error creating room ${roomData.name}:`, error.message);
      }
    }

    console.log(`🎉 Sample data seeding completed! Created ${roomCount} rooms.`);
    return { success: true, message: `Created ${roomCount} rooms` };
    
  } catch (error) {
    console.error('❌ Error seeding sample data:', error);
    return { success: false, message: error.message };
  }
};

const clearSampleData = async () => {
  try {
    const [sensorRes, roomRes, buildingRes, deviceRes] = await Promise.all([
      SensorData.deleteMany({}),
      Room.deleteMany({}),
      Building.deleteMany({}),
      IoTDevice.deleteMany({}),
    ]);

    console.log(
      `🗑️  All data cleared — SensorData: ${sensorRes.deletedCount}, Rooms: ${roomRes.deletedCount}, Buildings: ${buildingRes.deletedCount}, IoTDevices: ${deviceRes.deletedCount}`
    );
    return {
      success: true,
      message: 'All data cleared',
      deleted: {
        sensorData: sensorRes.deletedCount,
        rooms: roomRes.deletedCount,
        buildings: buildingRes.deletedCount,
        iotDevices: deviceRes.deletedCount,
      },
    };
  } catch (error) {
    console.error('❌ Error clearing data:', error);
    return { success: false, message: error.message };
  }
};

const syncBuildingNames = async () => {
  try {
    console.log('🔄 Syncing building names in rooms...');
    
    const rooms = await Room.find().populate('building', 'name');
    let updatedCount = 0;
    
    for (const room of rooms) {
      if (room.building && room.buildingName !== room.building.name) {
        room.buildingName = room.building.name;
        await room.save();
        updatedCount++;
      }
    }
    
    console.log(`✅ Synced building names for ${updatedCount} rooms`);
    return { success: true, message: `Synced ${updatedCount} rooms` };
  } catch (error) {
    console.error('❌ Error syncing building names:', error);
    return { success: false, message: error.message };
  }
};

module.exports = {
  seedSampleData,
  clearSampleData,
  syncBuildingNames
};