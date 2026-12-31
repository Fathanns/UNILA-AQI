require('dotenv').config();

const mongoose = require('mongoose');
const express = require('express');
const compression = require('compression');
const cors = require('cors');
const helmet = require('helmet');
const http = require('http');
const socketIo = require('socket.io');
const iotService = require('./services/iotService');
const notificationService = require('./services/notificationService');
const {
  authMiddleware,
  adminMiddleware,
  optionalAdminMiddleware,
} = require('./middleware/authMiddleware');
const { verifyToken } = require('./utils/auth');
const { formatLastEdited, isSuperAdminReq } = require('./utils/editAudit');
const { attachAuditMetadata } = require('./utils/changeHistory');
const { forceRefreshLimiter } = require('./middleware/rateLimiters');
const memoryCache = require('./utils/memoryCache');
const seedRoutes = require('./routes/seedRoutes');
const testRoutes = require('./routes/testRoutes');
const buildingRoutes = require('./routes/buildingRoutes');
const roomRoutes = require('./routes/roomRoutes');
const iotDeviceRoutes = require('./routes/iotDeviceRoutes');
const sensorDataRoutes = require('./routes/sensorDataRoutes');
const ingestRoutes = require('./routes/ingestRoutes'); // ✅ endpoint push dari device IoT

const User = require('./models/User');
const Building = require('./models/Building');
const Room = require('./models/Room');
const IoTDevice = require('./models/IoTDevice');
const authRoutes = require('./routes/authRoutes');
const adminUserRoutes = require('./routes/adminUserRoutes');

// ============================================================
// 1) VALIDASI ENVIRONMENT VARIABLE (FAIL FAST)
// ============================================================
if (!process.env.JWT_SECRET) {
  console.error('❌ FATAL: JWT_SECRET is not defined in environment variables');
  process.exit(1);
}

if (!process.env.MONGODB_URI) {
  console.error('❌ FATAL: MONGODB_URI is not defined in environment variables');
  process.exit(1);
}

const PORT = process.env.PORT || 5000;
const HOST = '0.0.0.0'; // ✅ WAJIB untuk Render / Docker / VPS
const DB_NAME = process.env.MONGODB_DB_NAME || 'data';

// CORS configurable via .env (CORS_ORIGIN=https://domain1.com,https://domain2.com)
// Jika tidak diset, default '*' agar aplikasi mobile Flutter tetap berjalan lancar.
const rawCorsOrigin = (process.env.CORS_ORIGIN || '').trim();
const allowedOrigins = rawCorsOrigin && rawCorsOrigin !== '*'
  ? rawCorsOrigin.split(',').map((o) => o.trim()).filter(Boolean)
  : null;

const corsOptions = allowedOrigins
  ? {
      origin: (origin, callback) => {
        // Izinkan request tanpa Origin header (aplikasi mobile native, curl, simulator IoT)
        if (!origin || allowedOrigins.includes(origin)) {
          return callback(null, true);
        }
        return callback(new Error('Origin tidak diizinkan oleh kebijakan CORS'));
      },
      methods: ['GET', 'POST', 'PUT', 'DELETE'],
      credentials: true,
    }
  : {
      origin: '*',
      methods: ['GET', 'POST', 'PUT', 'DELETE'],
      credentials: false,
    };

// ============================================================
// 2) SETUP EXPRESS + HTTP SERVER + SOCKET.IO
// ============================================================
const app = express();
const server = http.createServer(app);

// Handler error di level HTTP server (mis. port bentrok)
server.on('error', (err) => {
  console.error('❌ Server error:', err.message);
  if (err.code === 'EADDRINUSE') {
    console.error(`   Port ${PORT} sudah digunakan.`);
    console.error('   Hentikan proses lain di port tersebut atau ubah PORT di .env');
  }
  process.exit(1);
});

const io = socketIo(server, {
  cors: {
    origin: allowedOrigins || '*',
    methods: ['GET', 'POST', 'PUT', 'DELETE'],
    credentials: Boolean(allowedOrigins),
  },
  // ✅ Timeout lebih longgar untuk koneksi mobile (jaringan tidak stabil)
  pingTimeout: 60000,
  pingInterval: 25000,
});

// ============================================================
// 3) MIDDLEWARE
// ============================================================
// Diperlukan agar express-rate-limit membaca IP asli klien di balik Cloudflare Tunnel / reverse proxy
app.set('trust proxy', 1);

app.use(helmet({ crossOriginResourcePolicy: false }));
app.use(cors(corsOptions));
app.use(compression()); // kompresi gzip/deflate untuk mengecilkan payload JSON
app.use(express.json({ limit: '1mb' })); // batasi payload agar tidak disalahgunakan
app.set('socketio', io);

// ============================================================
// 4) ROUTES
// ============================================================
app.use('/api/auth', authRoutes);
app.use('/api/admin-users', adminUserRoutes);
app.use('/api/seed', seedRoutes);
app.use('/api/test', authMiddleware, adminMiddleware, testRoutes);
app.use('/api/buildings', buildingRoutes);
app.use('/api/rooms/:id/force-refresh', forceRefreshLimiter);
app.use('/api/rooms', roomRoutes);
app.use('/api/iot-devices', iotDeviceRoutes);
app.use('/api/sensor-data', sensorDataRoutes);
app.use('/api/ingest', ingestRoutes); // ✅ device mengirim data ke sini (POST /api/ingest/iot)

// Basic route (health check)
app.get('/', (req, res) => {
  res.json({
    message: 'UNILA AQI Backend API is running',
    database: mongoose.connection.readyState === 1 ? 'Connected' : 'Disconnected',
    dbName: mongoose.connection.db?.databaseName || DB_NAME,
    timestamp: new Date(),
    socketIO: 'Active',
    env: process.env.NODE_ENV || 'development',
  });
});

app.get('/api/simple-test', (req, res) => {
  res.json({
    message: 'Simple test endpoint working',
    timestamp: new Date(),
    status: 'OK',
    dbConnected: mongoose.connection.readyState === 1,
    socketConnected: io !== undefined,
  });
});

// ============================================================
// 5) SOCKET.IO CONNECTION HANDLER (dengan throttle request-refresh)
// ============================================================
let _lastSocketGlobalRefreshAt = 0;
const _lastSocketRefreshById = new Map();
const SOCKET_REFRESH_GLOBAL_COOLDOWN_MS = 3000;
const SOCKET_REFRESH_PER_SOCKET_COOLDOWN_MS = 5000;

const ADMIN_ROLES = ['admin', 'super_admin'];

io.use(async (socket, next) => {
  socket.data.isAdmin = false;
  try {
    const authToken =
      typeof socket.handshake.auth?.token === 'string'
        ? socket.handshake.auth.token.trim()
        : '';
    const authHeader = socket.handshake.headers?.authorization;
    const headerToken =
      typeof authHeader === 'string' && authHeader.startsWith('Bearer ')
        ? authHeader.slice(7).trim()
        : '';
    const token = authToken || headerToken;

    if (token) {
      const decoded = verifyToken(token);
      if (decoded && decoded.id) {
        const user = await User.findById(decoded.id).select(
          'username role isActive tokenVersion'
        );
        const tokenVersion = decoded.tokenVersion ?? 0;
        const currentVersion = user?.tokenVersion ?? 0;

        if (
          user &&
          user.isActive &&
          tokenVersion === currentVersion &&
          ADMIN_ROLES.includes(user.role)
        ) {
          socket.data.isAdmin = true;
          socket.data.user = {
            id: user._id.toString(),
            username: user.username,
            role: user.role,
          };
        }
      }
    }
  } catch (_) {
    socket.data.isAdmin = false;
  }
  return next();
});

io.on('connection', (socket) => {
  if (socket.data.isAdmin) {
    socket.join('admins');
    if (socket.data.user?.role === 'super_admin') {
      socket.join('super_admins');
    }
    console.log(
      `🔌 Admin connected: ${socket.id} (${socket.data.user?.username || 'admin'}, role: ${socket.data.user?.role})`
    );
  } else {
    console.log(`🔌 New client connected: ${socket.id}`);
  }

  socket.on('join-room', (roomId) => {
    if (typeof roomId !== 'string' || !roomId.trim()) return;
    socket.join(roomId);
    console.log(`📡 Socket ${socket.id} joined room: ${roomId}`);
    socket.emit('room-joined', {
      roomId: roomId,
      message: `Connected to room ${roomId}`,
      timestamp: new Date(),
    });
  });

  socket.on('leave-room', (roomId) => {
    if (typeof roomId !== 'string' || !roomId.trim()) return;
    socket.leave(roomId);
    console.log(`📡 Socket ${socket.id} left room: ${roomId}`);
  });

  socket.on('subscribe-dashboard', () => {
    socket.join('dashboard');
    console.log(`📊 Socket ${socket.id} subscribed to dashboard updates`);
    socket.emit('dashboard-subscribed', {
      message: 'Subscribed to dashboard updates',
      timestamp: new Date(),
    });
  });

  socket.on('unsubscribe-dashboard', () => {
    socket.leave('dashboard');
    console.log(`📊 Socket ${socket.id} unsubscribed from dashboard`);
  });

  socket.on('subscribe-room-updates', (roomId) => {
    if (typeof roomId !== 'string' || !roomId.trim()) return;
    socket.join(`room-updates-${roomId}`);
    console.log(`📡 Socket ${socket.id} subscribed to room ${roomId} updates`);
  });

  socket.on('request-refresh', (data) => {
    const now = Date.now();
    const lastBySocket = _lastSocketRefreshById.get(socket.id) || 0;

    if (
      now - lastBySocket < SOCKET_REFRESH_PER_SOCKET_COOLDOWN_MS ||
      now - _lastSocketGlobalRefreshAt < SOCKET_REFRESH_GLOBAL_COOLDOWN_MS
    ) {
      socket.emit('refresh-acknowledged', {
        message: 'Data baru saja diperbarui, coba lagi beberapa detik lagi',
        throttled: true,
        timestamp: new Date(),
      });
      return;
    }

    _lastSocketRefreshById.set(socket.id, now);
    _lastSocketGlobalRefreshAt = now;

    const roomId = typeof data?.roomId === 'string' ? data.roomId.trim() : '';
    console.log(`🔄 Socket ${socket.id} requested refresh${roomId ? ` for room ${roomId}` : ''}`);

    if (roomId) {
      socket.to(roomId).emit('room-refresh-requested', {
        requestedBy: socket.id,
        timestamp: new Date(),
      });
    } else {
      iotService.pollAllIoTDevices().catch((e) => {
        console.error('❌ iotService.pollAllIoTDevices error:', e.message);
      });

      io.emit('refresh-started', {
        requestedBy: socket.id,
        timestamp: new Date(),
      });
    }

    socket.emit('refresh-acknowledged', {
      message: 'Refresh request received',
      throttled: false,
      timestamp: new Date(),
    });
  });

  socket.on('disconnect', (reason) => {
    _lastSocketRefreshById.delete(socket.id);
    console.log(`🔌 Client disconnected: ${socket.id} (reason: ${reason})`);
    socket.to('dashboard').emit('client-disconnected', {
      socketId: socket.id,
      timestamp: new Date(),
      reason: reason,
    });
  });

  socket.on('ping', (data) => {
    const clientTime = data?.timestamp;
    socket.emit('pong', {
      serverTime: new Date(),
      clientTime: clientTime,
      latency: clientTime ? Date.now() - new Date(clientTime).getTime() : null,
    });
  });

  socket.emit('connected', {
    socketId: socket.id,
    message: 'Connected to UNILA AQI WebSocket server',
    timestamp: new Date(),
    serverInfo: {
      name: 'UNILA AQI Backend',
      version: '1.0.0',
      features: ['real-time-updates', 'room-monitoring', 'dashboard-updates', 'device-push'],
    },
  });
});

// ============================================================
// 6) HELPER BROADCAST (opsional — dipakai modul lain bila perlu)
// ============================================================
const broadcastRoomUpdate = (roomId, data) => {
  if (io) {
    io.to(roomId).emit('room-update', {
      roomId,
      data,
      timestamp: new Date(),
    });
    console.log(`📢 Broadcast update to room ${roomId}: AQI ${data.aqi}`);
  }
};

const broadcastToAll = (event, data) => {
  if (io) {
    io.emit(event, data);
  }
};

module.exports = { broadcastRoomUpdate, broadcastToAll };

// ============================================================
// 7) SEED ADMIN & SYNC HELPERS
// ============================================================
async function syncBuildingNames() {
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

    if (updatedCount > 0) {
      console.log(`✅ Synced building names for ${updatedCount} rooms`);
    } else {
      console.log('✅ All room building names are already synced');
    }
  } catch (error) {
    console.error('❌ Error syncing building names:', error.message);
  }
}

const seedInitialAdmin = async () => {
  try {
    const { hashPassword } = require('./utils/auth');
    const adminExists = await User.findOne({ role: { $in: ['admin', 'super_admin'] } });

    if (adminExists) {
      console.log('✅ Admin user already exists');
      return;
    }

    const initialPassword = (process.env.INITIAL_ADMIN_PASSWORD || '').trim();
    if (!initialPassword) {
      console.warn(
        '⚠️  Belum ada akun admin di database. Set INITIAL_ADMIN_PASSWORD di .env lalu restart, atau registrasi lewat /api/auth/register-admin.'
      );
      return;
    }

    const initialUsername = (process.env.INITIAL_ADMIN_USERNAME || 'admin').trim();
    const initialEmail = (process.env.INITIAL_ADMIN_EMAIL || 'admin@unila-aqi.ac.id')
      .trim()
      .toLowerCase();

    const hashedPassword = await hashPassword(initialPassword);
    const admin = new User({
      username: initialUsername,
      password: hashedPassword,
      email: initialEmail,
      role: 'super_admin',
    });

    await admin.save();
    console.log(`✅ Initial admin user created (username: ${initialUsername})`);
  } catch (error) {
    console.error('❌ Error seeding admin:', error.message);
  }
};

// ============================================================
// 8) ENDPOINT FORCE-REFRESH (request coalescing + cooldown 8 detik)
// ============================================================
let _lastForceRefreshAt = 0;
let _inFlightForceRefresh = null;
const FORCE_REFRESH_COOLDOWN_MS = 8000;
const ROOMS_PUBLIC_CACHE_KEY = 'rooms:public';
const ROOMS_PUBLIC_TTL_MS = 5000;

async function _fetchEnrichedRooms(includeHidden = false, { includeAdminId = false } = {}) {
  const filter = includeHidden ? {} : { isVisibleOnDashboard: { $ne: false } };
  const [rooms, devices] = await Promise.all([
    Room.find(filter)
      .populate('building', 'name code')
      .populate('lastEditedBy', 'name username adminId')
      .sort({ name: 1 })
      .lean(),
    IoTDevice.find({}, 'name').lean(),
  ]);
  const deviceNameById = new Map(
    devices.map((d) => [d._id.toString(), d.name])
  );
  const formattedRooms = rooms.map((room) => {
    const obj = formatLastEdited(room, { includeAdminId });
    const deviceId = obj.iotDeviceId ? obj.iotDeviceId.toString() : null;
    obj.iotDeviceName = deviceId ? (deviceNameById.get(deviceId) ?? null) : null;
    return obj;
  });
  return attachAuditMetadata(formattedRooms, {
    entityType: 'room',
    includeAdminId,
  });
}

async function _getRoomsForCaller(includeHidden, { includeAdminId = false } = {}) {
  if (!includeHidden) {
    return memoryCache.getOrSet(ROOMS_PUBLIC_CACHE_KEY, ROOMS_PUBLIC_TTL_MS, () =>
      _fetchEnrichedRooms(false, { includeAdminId: false })
    );
  }
  return _fetchEnrichedRooms(true, { includeAdminId });
}

app.post('/api/force-refresh', forceRefreshLimiter, optionalAdminMiddleware, async (req, res) => {
  try {
    const includeHidden = Boolean(req.isAdmin);
    const includeAdminId = isSuperAdminReq(req);

    // Jika sudah ada proses force-refresh yang sedang berjalan, gabungkan (coalesce)
    // agar tidak menembak perangkat IoT berulang kali secara bersamaan.
    if (_inFlightForceRefresh) {
      const result = await _inFlightForceRefresh;
      const rooms = await _getRoomsForCaller(includeHidden, { includeAdminId });
      return res.json({
        success: true,
        coalesced: true,
        message: 'Data diperbarui bersama proses refresh aktif',
        timestamp: new Date(),
        result,
        rooms,
      });
    }

    const now = Date.now();
    if (now - _lastForceRefreshAt < FORCE_REFRESH_COOLDOWN_MS) {
      const rooms = await _getRoomsForCaller(includeHidden, { includeAdminId });
      return res.json({
        success: true,
        throttled: true,
        message: 'Data baru saja diperbarui',
        timestamp: new Date(),
        rooms,
      });
    }
    _lastForceRefreshAt = now;

    _inFlightForceRefresh = (async () => {
      try {
        return await iotService.forcePollAll();
      } finally {
        memoryCache.invalidate(ROOMS_PUBLIC_CACHE_KEY);
        _inFlightForceRefresh = null;
      }
    })();

    const result = await _inFlightForceRefresh;
    const rooms = await _getRoomsForCaller(includeHidden, { includeAdminId });

    res.json({
      success: true,
      message: 'Force refresh completed',
      timestamp: new Date(),
      result,
      rooms,
      services: {
        iot: 'Forced polling completed',
      },
    });
  } catch (error) {
    console.error('❌ Force refresh error:', error);
    res.status(500).json({
      success: false,
      message: 'Gagal melakukan refresh',
    });
  }
});

// ============================================================
// 9) 404 & ERROR HANDLER (setelah semua route)
// ============================================================
app.use((req, res) => {
  res.status(404).json({
    success: false,
    message: 'Endpoint not found',
    path: req.originalUrl,
    method: req.method,
  });
});

app.use((err, req, res, next) => {
  console.error('❌ Unhandled error:', err.message);
  const statusCode = err.status && Number.isInteger(err.status) ? err.status : 500;
  res.status(statusCode).json({
    success: false,
    message: statusCode >= 500 ? 'Terjadi kesalahan pada server' : err.message,
  });
});

// ============================================================
// 10) MONGODB CONNECT + START SERVER
// ============================================================
mongoose
  .connect(process.env.MONGODB_URI, {
    dbName: DB_NAME,
    serverSelectionTimeoutMS: 15000, // toleransi cold start Atlas
    family: 4, // paksa IPv4 agar koneksi Atlas stabil saat ganti Wi-Fi
  })
  .then(async () => {
    console.log('✅ Connected to MongoDB Atlas');
    console.log(`📊 Database: ${mongoose.connection.db.databaseName}`);
    console.log(`📍 Host: ${mongoose.connection.host}`);

    // Drop index lama & buat ulang yang sparse untuk Building.code
    try {
      await Building.syncIndexes();
      console.log('✅ Building indexes synced (code sparse)');
    } catch (syncErr) {
      console.error('⚠️  Building index sync warning:', syncErr.message);
    }

    // Seed admin awal (jika belum ada) & sync nama gedung pada ruangan
    await seedInitialAdmin();
    await syncBuildingNames();

    // Inisialisasi Firebase Admin (FCM) untuk push notification
    notificationService.init();

    // Start background services (push mode + auto health probe 5 detik)
    iotService.start(io);

    console.log('✅ All services started');
    console.log('   - IoT Service: ACTIVE (device push mode, auto health probe 5s)');

    // ✅ START SERVER SETELAH SEMUA SIAP
    server.listen(PORT, HOST, () => {
      console.log('═══════════════════════════════════════════════════════');
      console.log(`🚀 Server running on http://${HOST}:${PORT}`);
      console.log(`🌐 API Base URL: /api`);
      console.log(`📥 Device ingest: POST /api/ingest/iot`);
      console.log(`📡 WebSocket ready`);
      console.log(`🔌 Socket.IO ready for real-time updates`);
      console.log(`🌍 Environment: ${process.env.NODE_ENV || 'development'}`);
      console.log('═══════════════════════════════════════════════════════');
    });
  })
  .catch((err) => {
    console.error('❌ MongoDB connection error:', err.message);
    const uri = process.env.MONGODB_URI || '';
    const maskedUri = uri.replace(/:[^:@]*@/, ':****@');
    console.error('Connection string:', maskedUri);
    console.error('⚠️  Server tidak akan dijalankan sampai DB tersambung.');
    process.exit(1); // ✅ Render akan tahu deploy gagal
  });

// ============================================================
// 11) GRACEFUL SHUTDOWN (penting untuk Render)
// ============================================================
let isShuttingDown = false;

const shutdown = async (signal) => {
  if (isShuttingDown) return;
  isShuttingDown = true;

  console.log(`\n⚠️  Received ${signal}. Shutting down gracefully...`);

  try {
    iotService.stop();
    console.log('⏹️  Background services stopped');
  } catch (e) {
    console.error('⚠️  Error stopping services:', e.message);
  }

  try {
    io.close(() => console.log('🔌 Socket.IO closed'));
  } catch (e) {
    console.error('⚠️  Error closing Socket.IO:', e.message);
  }

  server.close(() => {
    console.log('🛑 HTTP server closed');
  });

  try {
    await mongoose.disconnect();
    console.log('🔌 MongoDB disconnected');
  } catch (e) {
    console.error('⚠️  Error disconnecting MongoDB:', e.message);
  }

  setTimeout(() => {
    console.error('⏱️  Forcing exit after 10s');
    process.exit(1);
  }, 10000).unref();

  process.exit(0);
};

process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));

process.on('unhandledRejection', (reason) => {
  console.error('❌ Unhandled Rejection:', reason);
});

process.on('uncaughtException', (err) => {
  console.error('❌ Uncaught Exception:', err);
  shutdown('uncaughtException');
});