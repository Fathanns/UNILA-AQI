import 'dart:async';
import 'dart:math';

import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:flutter/foundation.dart';
import 'package:unila_aqi/core/services/storage_service.dart';

class SocketService {
  static final SocketService _instance = SocketService._internal();
  factory SocketService() => _instance;
  SocketService._internal();

  IO.Socket? _socket;
  bool _isConnected = false;
  String? _currentRoomId;
  final Map<String, List<Function(dynamic)>> _eventHandlers = {};
  Timer? _reconnectTimer;
  Timer? _connectTimeoutTimer;
  int _reconnectAttempts = 0;
  final int _maxReconnectAttempts = 5;
  final Random _random = Random();
  static const int _minReconnectDelayMs = 3000;
  static const int _maxReconnectDelayMs = 8000;
  bool _isConnecting = false;
  String? _connectedToken;
  
  // Connection state management
  final StreamController<bool> _connectionController = StreamController<bool>.broadcast();
  final StreamController<Map<String, dynamic>> _dataController = StreamController<Map<String, dynamic>>.broadcast();

  // Getters
  bool get isConnected => _isConnected;
  bool get isConnecting => _isConnecting;
  IO.Socket? get socket => _socket;
  Stream<bool> get connectionStream => _connectionController.stream;
  Stream<Map<String, dynamic>> get dataStream => _dataController.stream;

  // FIXED: helper untuk validasi payload socket.
  // Mengembalikan Map yang aman atau null jika data bukan Map.
  Map<String, dynamic>? _asMap(dynamic data) {
    if (data == null) return null;
    if (data is Map<String, dynamic>) return data;
    if (data is Map) {
      try {
        return Map<String, dynamic>.from(data);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  // Connect to server
  Future<void> connect({String? token, bool readStoredTokenIfNull = true}) async {
    if (_isConnecting || _isConnected) {
      if (kDebugMode) {
        print('⚠️ Socket is already connecting or connected');
      }
      return;
    }

    try {
      final rawToken = (token != null && token.trim().isNotEmpty)
          ? token
          : (readStoredTokenIfNull ? await StorageService().getAuthToken() : null);
      final effectiveToken =
          (rawToken != null && rawToken.trim().isNotEmpty) ? rawToken.trim() : null;

      // Cek ulang setelah await agar pemanggilan connect() paralel tidak saling menimpa.
      if (_isConnecting || _isConnected) {
        return;
      }

      final pendingRoomId = _currentRoomId;

      // Disconnect existing socket if any sebelum menandai sedang connecting
      // agar flag _isConnecting tidak ikut ter-reset menjadi false.
      disconnect();

      _currentRoomId = pendingRoomId;
      _isConnecting = true;
      _connectedToken = effectiveToken;
      
      if (kDebugMode) {
        print('🔄 Connecting to WebSocket server...');
      }

      // enableForceNew() + disableMultiplex() wajib agar socket_io_client
      // tidak memakai ulang Manager cache yang baru saja di-destroy atau masih
      // membawa header Authorization/auth dari sesi sebelumnya (pengunjung/admin).
      final optionsBuilder = IO.OptionBuilder()
        .setTransports(['websocket', 'polling']) // Prefer WebSocket
        .enableForceNew()
        .disableMultiplex()
        .disableAutoConnect()
        .disableReconnection()
        .setTimeout(10000)
        .setExtraHeaders({
          if (effectiveToken != null) 'Authorization': 'Bearer $effectiveToken',
          'Cache-Control': 'no-cache',
        });

      if (effectiveToken != null) {
        optionsBuilder.setAuth({'token': effectiveToken});
      }

      // Create new socket connection with optimized settings
      _socket = IO.io(
        'https://api.vynsx.my.id', // Use localhost for emulator
        optionsBuilder.build(),
      );

      // Setup event listeners
      _setupEventListeners();

      // Connect manually with timeout
      _socket!.connect();
      
      // Set connection timeout
      _connectTimeoutTimer?.cancel();
      _connectTimeoutTimer = Timer(Duration(seconds: 10), () {
        if (_isConnecting && !_isConnected) {
          if (kDebugMode) {
            print('❌ Connection timeout');
          }
          _handleConnectionError('Connection timeout');
        }
      });

    } catch (e) {
      if (kDebugMode) {
        print('❌ Error connecting to WebSocket: $e');
      }
      _handleConnectionError(e.toString());
    }
  }

  // Setup event listeners
  void _setupEventListeners() {
    if (_socket == null) return;

    // Connection established
    _socket!.onConnect((_) {
      _isConnecting = false;
      _isConnected = true;
      _reconnectAttempts = 0;
      _connectTimeoutTimer?.cancel();
      _connectTimeoutTimer = null;
      
      if (_reconnectTimer != null) {
        _reconnectTimer!.cancel();
        _reconnectTimer = null;
      }
      
      if (kDebugMode) {
        print('✅ WebSocket Connected: ${_socket!.id}');
      }
      
      _connectionController.add(true);
      
      // Rejoin room if previously joined
      if (_currentRoomId != null) {
        joinRoom(_currentRoomId!);
      }
      
      // Subscribe to dashboard updates
      _socket!.emit('subscribe-dashboard');
    });

    // Connection disconnected
    _socket!.onDisconnect((_) {
      if (kDebugMode) {
        print('❌ WebSocket Disconnected');
      }
      
      _connectTimeoutTimer?.cancel();
      _connectTimeoutTimer = null;
      _isConnecting = false;
      _isConnected = false;
      _connectedToken = null;
      _connectionController.add(false);
      
      // Try to reconnect
      _scheduleReconnect();
    });

    // Connection error
    _socket!.onError((data) {
      if (kDebugMode) {
        print('❌ WebSocket Error: $data');
      }
      _handleConnectionError(data.toString());
    });

    // Connect error
    _socket!.onConnectError((data) {
      if (kDebugMode) {
        print('❌ WebSocket Connect Error: $data');
      }
      _handleConnectionError(data.toString());
    });

    // Ping-Pong for connection testing
    _socket!.on('pong', (data) {
      if (kDebugMode) {
        print('🏓 Pong received: $data');
      }
    });

    // Room update handler - OPTIMIZED
    // FIXED: guard data agar tidak TypeError saat payload rusak.
    _socket!.on('room-update', (data) {
      final map = _asMap(data);
      if (map == null) return;

      if (kDebugMode) {
        print('📡 Room update received: ${map['roomId']}');
      }
      
      // Add timestamp if not present
      if (map['timestamp'] == null) {
        map['timestamp'] = DateTime.now().toIso8601String();
      }
      
      // Call registered handlers for this event
      if (_eventHandlers.containsKey('room-update')) {
        for (final handler in _eventHandlers['room-update']!) {
          try {
            handler(map);
          } catch (e) {
            if (kDebugMode) {
              print('❌ Error in room-update handler: $e');
            }
          }
        }
      }
      
      // Broadcast to data stream
      _dataController.add({
        'type': 'room-update',
        'data': map,
        'timestamp': DateTime.now()
      });
    });

    // Dashboard update handler
    // FIXED: guard data agar tidak TypeError saat payload rusak.
    _socket!.on('dashboard-update', (data) {
      final map = _asMap(data);
      if (map == null) return;

      if (kDebugMode) {
        print('📊 Dashboard update: ${map['type']}');
      }
      
      // Call registered handlers
      if (_eventHandlers.containsKey('dashboard-update')) {
        for (final handler in _eventHandlers['dashboard-update']!) {
          try {
            handler(map);
          } catch (e) {
            if (kDebugMode) {
              print('❌ Error in dashboard-update handler: $e');
            }
          }
        }
      }
      
      // Broadcast to data stream
      _dataController.add({
        'type': 'dashboard-update',
        'data': map,
        'timestamp': DateTime.now()
      });
    });

    // 🔥 BARU: Dashboard room updated handler
    // FIXED: guard data agar tidak TypeError saat payload rusak.
    _socket!.on('dashboard-room-updated', (data) {
      final map = _asMap(data);
      if (map == null) return;

      if (kDebugMode) {
        final room = map['room'];
        final roomName = (room is Map) ? room['name'] : null;
        print('📊 Dashboard room updated: ${map['action']} - $roomName');
      }
      
      // Call registered handlers
      if (_eventHandlers.containsKey('dashboard-room-updated')) {
        for (final handler in _eventHandlers['dashboard-room-updated']!) {
          try {
            handler(map);
          } catch (e) {
            if (kDebugMode) {
              print('❌ Error in dashboard-room-updated handler: $e');
            }
          }
        }
      }
      
      // Broadcast to data stream
      _dataController.add({
        'type': 'dashboard-room-updated',
        'data': map,
        'timestamp': DateTime.now()
      });
    });

    // FIXED: guard data agar tidak TypeError saat payload rusak.
    _socket!.on('room-deleted', (data) {
      final map = _asMap(data);
      if (map == null) return;

      if (kDebugMode) {
        print('🗑️ Room deleted event received: ${map['roomName']} (${map['roomId']})');
      }
      
      // Call registered handlers
      if (_eventHandlers.containsKey('room-deleted')) {
        for (final handler in _eventHandlers['room-deleted']!) {
          try {
            handler(map);
          } catch (e) {
            if (kDebugMode) {
              print('❌ Error in room-deleted handler: $e');
            }
          }
        }
      }
      
      // Broadcast to data stream
      _dataController.add({
        'type': 'room-deleted',
        'data': map,
        'timestamp': DateTime.now()
      });
    });

    // 🔥 BARU: Room name changed handler
    // FIXED: guard data agar tidak TypeError saat payload rusak.
    _socket!.on('room-name-changed', (data) {
      final map = _asMap(data);
      if (map == null) return;

      final oldName = map['oldName']?.toString() ?? '-';
      final newName = map['newName']?.toString() ?? '-';

      if (kDebugMode) {
        print('✏️ Room name changed: $oldName -> $newName');
      }
      
      // Call registered handlers
      if (_eventHandlers.containsKey('room-name-changed')) {
        for (final handler in _eventHandlers['room-name-changed']!) {
          try {
            handler(map);
          } catch (e) {
            if (kDebugMode) {
              print('❌ Error in room-name-changed handler: $e');
            }
          }
        }
      }
      
      // Broadcast to data stream
      _dataController.add({
        'type': 'room-name-changed',
        'data': map,
        'timestamp': DateTime.now()
      });
    });

    // 🔥 BARU: Room building changed handler
    // FIXED: guard data agar tidak TypeError saat payload rusak.
    _socket!.on('room-building-changed', (data) {
      final map = _asMap(data);
      if (map == null) return;

      if (kDebugMode) {
        print('🏢 Room building changed: ${map['roomId']}');
      }
      
      // Call registered handlers
      if (_eventHandlers.containsKey('room-building-changed')) {
        for (final handler in _eventHandlers['room-building-changed']!) {
          try {
            handler(map);
          } catch (e) {
            if (kDebugMode) {
              print('❌ Error in room-building-changed handler: $e');
            }
          }
        }
      }
    });

    // 🔥 BARU: IoT device status realtime handler (online/offline)
    // Building updated handler (nama/kode gedung diubah)
    _socket!.on('building-updated', (data) {
      final map = _asMap(data);
      if (map == null) return;

      if (kDebugMode) {
        print('🏢 Building updated: ${map['buildingId']} -> ${map['name']}');
      }

      if (_eventHandlers.containsKey('building-updated')) {
        for (final handler in _eventHandlers['building-updated']!) {
          try {
            handler(map);
          } catch (e) {
            if (kDebugMode) {
              print('❌ Error in building-updated handler: $e');
            }
          }
        }
      }

      _dataController.add({
        'type': 'building-updated',
        'data': map,
        'timestamp': DateTime.now(),
      });
    });

    // Admin password changed / reset handler (pencabutan sesi realtime di perangkat lain)
    _socket!.on('admin-password-changed', (data) {
      final map = _asMap(data);
      if (map == null) return;

      if (kDebugMode) {
        print('🔒 Admin password changed: version=${map['tokenVersion']} (${map['reason']})');
      }

      if (_eventHandlers.containsKey('admin-password-changed')) {
        for (final handler in _eventHandlers['admin-password-changed']!) {
          try {
            handler(map);
          } catch (e) {
            if (kDebugMode) {
              print('❌ Error in admin-password-changed handler: $e');
            }
          }
        }
      }

      _dataController.add({
        'type': 'admin-password-changed',
        'data': map,
        'timestamp': DateTime.now(),
      });
    });

    _socket!.on('iot-device-status', (data) {
      final map = _asMap(data);
      if (map == null) return;

      if (kDebugMode) {
        print('📡 IoT device status: ${map['name']} -> ${map['status']}');
      }

      if (_eventHandlers.containsKey('iot-device-status')) {
        for (final handler in _eventHandlers['iot-device-status']!) {
          try {
            handler(map);
          } catch (e) {
            if (kDebugMode) {
              print('❌ Error in iot-device-status handler: $e');
            }
          }
        }
      }

      _dataController.add({
        'type': 'iot-device-status',
        'data': map,
        'timestamp': DateTime.now()
      });
    });

    // 🔥 BARU: IoT device CRUD realtime handler (created/updated/deleted)
    _socket!.on('iot-device-updated', (data) {
      final map = _asMap(data);
      if (map == null) return;

      if (kDebugMode) {
        print('📡 IoT device updated: ${map['action']} (${map['deviceId']})');
      }

      if (_eventHandlers.containsKey('iot-device-updated')) {
        for (final handler in _eventHandlers['iot-device-updated']!) {
          try {
            handler(map);
          } catch (e) {
            if (kDebugMode) {
              print('❌ Error in iot-device-updated handler: $e');
            }
          }
        }
      }

      _dataController.add({
        'type': 'iot-device-updated',
        'data': map,
        'timestamp': DateTime.now()
      });
    });

    // Admin users CRUD / profile realtime handler (khusus room admins)
    _socket!.on('admin-users-updated', (data) {
      final map = _asMap(data);
      if (map == null) return;

      if (kDebugMode) {
        print('👤 Admin users updated: ${map['action']} (${map['userId']})');
      }

      if (_eventHandlers.containsKey('admin-users-updated')) {
        for (final handler in _eventHandlers['admin-users-updated']!) {
          try {
            handler(map);
          } catch (e) {
            if (kDebugMode) {
              print('❌ Error in admin-users-updated handler: $e');
            }
          }
        }
      }

      _dataController.add({
        'type': 'admin-users-updated',
        'data': map,
        'timestamp': DateTime.now()
      });
    });

    // Change history realtime handler (khusus room admins)
    _socket!.on('change-history-updated', (data) {
      final map = _asMap(data);
      if (map == null) return;

      if (kDebugMode) {
        print('🕒 Change history updated: ${map['entityType']} (${map['entityId']}) - ${map['action']}');
      }

      if (_eventHandlers.containsKey('change-history-updated')) {
        for (final handler in _eventHandlers['change-history-updated']!) {
          try {
            handler(map);
          } catch (e) {
            if (kDebugMode) {
              print('❌ Error in change-history-updated handler: $e');
            }
          }
        }
      }

      _dataController.add({
        'type': 'change-history-updated',
        'data': map,
        'timestamp': DateTime.now()
      });
    });

    // Global notification handler
    // FIXED: guard data agar tidak TypeError saat payload rusak.
    _socket!.on('notification', (data) {
      final map = _asMap(data);
      if (map == null) return;

      if (kDebugMode) {
        print('🔔 Notification received: ${map['message']}');
      }
      
      if (_eventHandlers.containsKey('notification')) {
        for (final handler in _eventHandlers['notification']!) {
          try {
            handler(map);
          } catch (e) {
            if (kDebugMode) {
              print('❌ Error in notification handler: $e');
            }
          }
        }
      }
    });
  }

  // Handle connection error
  void _handleConnectionError(String error) {
    final wasConnected = _isConnected;
    _connectTimeoutTimer?.cancel();
    _connectTimeoutTimer = null;
    _isConnecting = false;
    _isConnected = false;
    _connectedToken = null;
    if (wasConnected) {
      _connectionController.add(false);
    }
    
    if (kDebugMode) {
      print('⚠️ Connection error: $error');
    }
    
    _scheduleReconnect();
  }

  // Schedule reconnection
  void _scheduleReconnect() {
    if (_reconnectAttempts >= _maxReconnectAttempts) {
      if (kDebugMode) {
        print('⚠️ Max reconnection attempts reached');
      }
      return;
    }

    if (_reconnectTimer == null || !_reconnectTimer!.isActive) {
      _reconnectAttempts++;
      final jitterMs = _minReconnectDelayMs +
          _random.nextInt(_maxReconnectDelayMs - _minReconnectDelayMs + 1);
      final reconnectDelay = Duration(milliseconds: jitterMs);

      if (kDebugMode) {
        print(
          '🔄 Scheduling reconnect attempt $_reconnectAttempts in '
          '${(jitterMs / 1000).toStringAsFixed(1)}s',
        );
      }

      _reconnectTimer = Timer(reconnectDelay, () async {
        if (!_isConnected && !_isConnecting) {
          if (kDebugMode) {
            print('🔄 Attempting to reconnect...');
          }
          // Get new token if needed
          final storageService = StorageService();
          final token = await storageService.getAuthToken();
          await connect(token: token);
        }
      });
    }
  }

  // Join a room
  void joinRoom(String roomId) {
    if (_socket != null && _isConnected) {
      _socket!.emit('join-room', roomId);
      _currentRoomId = roomId;
      
      if (kDebugMode) {
        print('📡 Joined room: $roomId');
      }
    } else {
      if (kDebugMode) {
        print('⚠️ Socket not connected, queuing room join');
      }
      _currentRoomId = roomId;
      
      // Try to connect
      if (!_isConnecting) {
        connect();
      }
    }
  }

  // Leave a room
  void leaveRoom(String roomId) {
    if (_socket != null && _isConnected) {
      _socket!.emit('leave-room', roomId);
      if (_currentRoomId == roomId) {
        _currentRoomId = null;
      }
      
      if (kDebugMode) {
        print('📡 Left room: $roomId');
      }
    }
  }

  // Send ping to test connection
  void ping() {
    if (_socket != null && _isConnected) {
      _socket!.emit('ping');
      
      if (kDebugMode) {
        print('🏓 Ping sent');
      }
    }
  }

  // Request manual refresh
  void requestRefresh() {
    if (_socket != null && _isConnected) {
      _socket!.emit('request-refresh');
      
      if (kDebugMode) {
        print('🔄 Manual refresh requested');
      }
    }
  }

  // Register event handler
  void on(String event, Function(dynamic) handler) {
    if (!_eventHandlers.containsKey(event)) {
      _eventHandlers[event] = [];
    }
    _eventHandlers[event]!.add(handler);
  }

  // Unregister event handler
  void off(String event, [Function(dynamic)? handler]) {
    if (_eventHandlers.containsKey(event)) {
      if (handler != null) {
        _eventHandlers[event]!.remove(handler);
        if (_eventHandlers[event]!.isEmpty) {
          _eventHandlers.remove(event);
        }
      } else {
        _eventHandlers.remove(event);
      }
    }
  }

  /// Paksa reconnect segera saat jaringan / server pulih.
  Future<void> ensureConnected() async {
    if (_isConnected || _isConnecting) return;

    _reconnectAttempts = 0;
    if (_reconnectTimer != null) {
      _reconnectTimer!.cancel();
      _reconnectTimer = null;
    }

    final storageService = StorageService();
    final token = await storageService.getAuthToken();
    await connect(token: token);
  }

  /// Putus koneksi lama lalu sambung ulang menggunakan token autentikasi terbaru
  /// agar keanggotaan room Socket.IO `admins` di backend langsung sinkron
  /// setelah admin login, ganti password, atau logout.
  Future<void> reconnectWithCurrentAuth() async {
    final rawToken = await StorageService().getAuthToken();
    final normalizedToken =
        (rawToken != null && rawToken.trim().isNotEmpty) ? rawToken.trim() : null;

    if (!_isConnected && !_isConnecting && _socket == null) {
      return;
    }

    if (_isConnected && _connectedToken == normalizedToken) {
      return;
    }

    final previousRoomId = _currentRoomId;
    disconnect();
    _currentRoomId = previousRoomId;
    await connect(token: normalizedToken, readStoredTokenIfNull: false);
  }

  // Disconnect from server
  void disconnect() {
    _connectTimeoutTimer?.cancel();
    _connectTimeoutTimer = null;

    if (_reconnectTimer != null) {
      _reconnectTimer!.cancel();
      _reconnectTimer = null;
    }

    if (_socket != null) {
      final wasConnected = _isConnected;
      final oldSocket = _socket!;

      // Leave current room
      if (_currentRoomId != null) {
        leaveRoom(_currentRoomId!);
      }

      // Lepas listener lifecycle lebih dulu agar disconnect() terencana
      // tidak memicu _scheduleReconnect() dengan socket lama.
      oldSocket.off('connect');
      oldSocket.off('disconnect');
      oldSocket.off('error');
      oldSocket.off('connect_error');

      // Disconnect socket
      oldSocket.disconnect();
      oldSocket.destroy();
      _socket = null;
      
      _isConnecting = false;
      _isConnected = false;
      _connectedToken = null;
      _currentRoomId = null;
      _eventHandlers.clear();
      _reconnectAttempts = 0;
      
      if (wasConnected) {
        _connectionController.add(false);
      }
      
      if (kDebugMode) {
        print('🔌 WebSocket disconnected');
      }
    }
  }

  // Check connection status
  Future<bool> checkConnection() async {
    if (_socket != null && _isConnected) {
      try {
        // Send ping and wait for pong
        final completer = Completer<bool>();
        
        final tempHandler = (data) {
          completer.complete(true);
        };
        
        _socket!.once('pong', tempHandler);
        ping();
        
        return await completer.future.timeout(
          Duration(seconds: 3),
          onTimeout: () {
            _socket!.off('pong', tempHandler);
            return false;
          },
        );
      } catch (e) {
        return false;
      }
    }
    return false;
  }

  // Clean up resources
  void dispose() {
    disconnect();
    _connectionController.close();
    _dataController.close();
  }
}