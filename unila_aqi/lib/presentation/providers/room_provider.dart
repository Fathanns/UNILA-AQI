import 'dart:async';
import 'package:flutter/material.dart';
import 'package:unila_aqi/data/repositories/room_repository.dart';
import 'package:unila_aqi/core/services/socket_service.dart';
import 'package:unila_aqi/core/services/api_service.dart';
import 'package:unila_aqi/core/services/storage_service.dart';
import 'package:unila_aqi/core/services/room_preference_service.dart';
import 'package:unila_aqi/core/services/notification_service.dart';
import '../../data/models/room.dart';
import '../../data/models/room_realtime.dart';

class RoomProvider with ChangeNotifier {
  final RoomRepository _roomRepository = RoomRepository();
  final SocketService _socketService = SocketService();
  final ApiService _apiService = ApiService();
  final StorageService _storageService = StorageService();
  final RoomPreferenceService _preferenceService = RoomPreferenceService();
  final NotificationService _notificationService = NotificationService();

  RoomProvider() {
    _preferenceService.addListener(_onPreferencesChanged);
  }

  void _onPreferencesChanged() {
    _applyFilters();
    notifyListeners();
  }

  static const String _cacheKey = 'cache_dashboard_rooms';

  // Debounce untuk reload penuh saat ada perubahan struktur ruangan.
  // Ini dipicu oleh event, bukan timer periodik.
  static const Duration _reloadDebounce = Duration(milliseconds: 1200);

  List<Room> _rooms = [];
  List<Room> _filteredRooms = [];
  String _selectedBuilding = 'Semua Gedung';
  String _sortBy = 'A-Z';
  String _searchQuery = '';

  bool _isLoading = false;
  bool _hasError = false;
  String _errorMessage = '';
  bool _socketConnected = false;
  bool _isRefreshing = false;
  bool _wasDisconnected = false;

  DateTime _lastUpdate = DateTime.now();

  final Map<String, bool> _pendingVisibility = {};

  StreamSubscription<bool>? _connectionSubscription;
  StreamSubscription<Map<String, dynamic>>? _dataSubscription;
  Timer? _reloadTimer;

  List<Room> get rooms => _filteredRooms;
  List<Room> get allRooms => _rooms;
  List<Room> get visibleRooms =>
      _rooms.where((room) => room.isVisibleOnDashboard).toList();
  bool get hasHiddenRoomsByPreference =>
      visibleRooms.any((room) => !_preferenceService.isRoomVisible(room.id));
  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing;
  bool get hasError => _hasError;
  String get errorMessage => _errorMessage;
  String get selectedBuilding => _selectedBuilding;
  String get sortBy => _sortBy;
  String get searchQuery => _searchQuery;
  bool get socketConnected => _socketConnected;
  DateTime get lastUpdate => _lastUpdate;

  List<String> get buildings {
    final buildingSet = <String>{};
    for (final room in _rooms) {
      if (room.isVisibleOnDashboard &&
          _preferenceService.isRoomVisible(room.id) &&
          room.buildingName.isNotEmpty) {
        buildingSet.add(room.buildingName);
      }
    }
    final sortedBuildings = buildingSet.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return ['Semua Gedung', ...sortedBuildings];
  }

  // ============================================================
  // SOCKET — dengarkan event realtime dari backend
  // ============================================================
  Future<void> initSocket() async {
    try {
      final token = await _storageService.getString('auth_token');
      await _socketService.connect(token: token);

      // Subscription dibuat sekali; pemanggilan ulang tidak menduplikasi listener.
      _connectionSubscription ??=
          _socketService.connectionStream.listen(_onConnectionChanged);
      _dataSubscription ??=
          _socketService.dataStream.listen(_onRealtimeEvent);

      _socketConnected = _socketService.isConnected;
      await _storageService.setSocketConnected(_socketConnected);

      notifyListeners();
    } catch (e) {
      print('❌ Error initializing socket: $e');
      _socketConnected = false;
    }
  }

  void _onConnectionChanged(bool connected) {
    _socketConnected = connected;

    if (!connected) {
      _wasDisconnected = true;
    } else if (_wasDisconnected) {
      // Koneksi pulih: sinkronkan sekali untuk mengambil event yang terlewat.
      _wasDisconnected = false;
      _scheduleReload();
    }

    notifyListeners();
  }

  void _onRealtimeEvent(Map<String, dynamic> event) {
    final raw = event['data'];
    if (raw is! Map) return;
    final data = Map<String, dynamic>.from(raw);

    switch (event['type']) {
      case 'dashboard-update':
        // Perubahan data sensor (IoT) — update in-place.
        _applyTelemetry(data);
        break;
      case 'dashboard-room-updated':
        // Ruangan dibuat / diubah (nama, gedung, device, visibilitas) — upsert snapshot.
        _applyRoomSnapshot(data);
        break;
      case 'room-deleted':
        final id = RoomRealtime.roomIdOf(data);
        if (id == null) return;
        _rooms.removeWhere((room) => room.id == id);
        _commitChange(syncNotificationTopics: true);
        break;
      case 'building-updated':
        final bId = data['buildingId']?.toString();
        final newName = data['name']?.toString();
        if (bId != null && newName != null && newName.isNotEmpty) {
          updateBuildingNameLocally(bId, newName);
        }
        break;
      case 'iot-device-updated':
        final action = data['action']?.toString();
        final rawDevice = data['device'];
        final deviceMap =
            rawDevice is Map ? Map<String, dynamic>.from(rawDevice) : null;
        final deviceId =
            (data['deviceId'] ?? deviceMap?['id'] ?? deviceMap?['_id'])
                ?.toString();
        if (deviceId == null || deviceId.isEmpty) return;

        bool changed = false;
        for (int i = 0; i < _rooms.length; i++) {
          if (_rooms[i].iotDeviceId == deviceId) {
            if (action == 'deleted') {
              _rooms[i] = RoomRealtime.merge(_rooms[i], {
                'iotDeviceId': null,
                'iotDeviceName': null,
              });
              changed = true;
            } else if (deviceMap?['name'] != null) {
              _rooms[i] = RoomRealtime.merge(_rooms[i], {
                'iotDeviceName': deviceMap!['name'].toString(),
              });
              changed = true;
            }
          }
        }
        if (changed) {
          _commitChange();
        }
        break;
    }
  }

  /// Update data sensor ruangan. Tidak ada request ke server bila snapshot
  /// sudah dikirim backend.
  void _applyTelemetry(Map<String, dynamic> data) {
    final id = RoomRealtime.roomIdOf(data);
    if (id == null) return;

    final snap = RoomRealtime.snapshotOf(data);
    if (snap == null) {
      _scheduleReload();
      return;
    }

    final idx = _rooms.indexWhere((r) => r.id == id);
    if (idx == -1) {
      // Ruangan belum ada di daftar lokal — ambil daftar terbaru.
      _scheduleReload();
      return;
    }

    _rooms[idx] = RoomRealtime.merge(_rooms[idx], snap);
    _commitChange();
  }

  void _applyRoomSnapshot(Map<String, dynamic> data) {
    final snap = RoomRealtime.snapshotOf(data);
    final id = RoomRealtime.roomIdOf(data);
    if (snap == null || id == null) {
      _scheduleReload();
      return;
    }

    final safeSnap = _pendingVisibility.containsKey(id)
        ? {
            ...snap,
            'isVisibleOnDashboard': _pendingVisibility[id],
          }
        : snap;

    bool visibilityOrStructureChanged = false;
    final idx = _rooms.indexWhere((r) => r.id == id);
    if (idx == -1) {
      _rooms.add(RoomRealtime.merge(null, safeSnap));
      visibilityOrStructureChanged = true;
    } else {
      final prevVisible = _rooms[idx].isVisibleOnDashboard;
      final updated = RoomRealtime.merge(_rooms[idx], safeSnap);
      _rooms[idx] = updated;
      if (prevVisible != updated.isVisibleOnDashboard) {
        visibilityOrStructureChanged = true;
      }
    }
    _commitChange(syncNotificationTopics: visibilityOrStructureChanged);
  }

  List<Room> _applyPendingVisibility(List<Room> rooms) {
    if (_pendingVisibility.isEmpty) return rooms;
    return rooms.map((r) {
      if (_pendingVisibility.containsKey(r.id)) {
        return RoomRealtime.merge(r, {
          'isVisibleOnDashboard': _pendingVisibility[r.id],
        });
      }
      return r;
    }).toList();
  }

  /// Perbarui status visibilitas ruangan di Dashboard secara instan (optimistic update)
  /// agar langsung tercermin saat admin menekan Back tanpa menunggu respons server.
  void setRoomVisibilityLocally(
    String roomId,
    bool isVisible, {
    bool pending = true,
  }) {
    if (pending) {
      _pendingVisibility[roomId] = isVisible;
    } else {
      _pendingVisibility.remove(roomId);
    }

    final idx = _rooms.indexWhere((r) => r.id == roomId);
    if (idx != -1 && _rooms[idx].isVisibleOnDashboard != isVisible) {
      _rooms[idx] = RoomRealtime.merge(_rooms[idx], {
        'isVisibleOnDashboard': isVisible,
      });
      _commitChange(syncNotificationTopics: true);
    }
  }

  /// Perbarui nama gedung di semua ruangan terkait secara instan
  /// (dipanggil dari event socket 'building-updated' maupun langsung setelah edit gedung).
  void updateBuildingNameLocally(String buildingId, String newName) {
    bool changed = false;
    String? previousName;

    for (int i = 0; i < _rooms.length; i++) {
      if (_rooms[i].buildingId == buildingId &&
          _rooms[i].buildingName != newName) {
        previousName ??= _rooms[i].buildingName;
        _rooms[i] = RoomRealtime.merge(_rooms[i], {'buildingName': newName});
        changed = true;
      }
    }

    if (changed) {
      if (previousName != null && _selectedBuilding == previousName) {
        _selectedBuilding = newName;
      }
      _commitChange();
      try {
        _storageService.setJson(_cacheKey, {
          'data': _rooms.map((r) => r.toJson()).toList(),
        });
      } catch (_) {}
    }
  }

  void _commitChange({bool syncNotificationTopics = false}) {
    _applyFilters();
    _lastUpdate = DateTime.now();
    notifyListeners();
    if (syncNotificationTopics) {
      unawaited(_notificationService.syncRooms(_rooms));
    }
  }

  /// Reload penuh, digabung (debounce) agar beberapa event beruntun
  /// hanya memicu satu request.
  void _scheduleReload() {
    _reloadTimer?.cancel();
    _reloadTimer = Timer(_reloadDebounce, () => _refreshSilently());
  }

  void _validateSelectedBuilding() {
    final availableBuildings = buildings;
    if (!availableBuildings.contains(_selectedBuilding)) {
      _selectedBuilding = 'Semua Gedung';
    }
  }

  void joinRoom(String roomId) {
    _socketService.joinRoom(roomId);
    _storageService.addSubscribedRoom(roomId);
  }

  void leaveRoom(String roomId) {
    _socketService.leaveRoom(roomId);
    _storageService.removeSubscribedRoom(roomId);
  }

  Future<void> checkSocketConnection() async {
    final isConnected = await _socketService.checkConnection();
    _socketConnected = isConnected;
    await _storageService.setSocketConnected(isConnected);
    notifyListeners();
  }

  Future<void> reconnectSocket() async {
    await initSocket();
  }

  Future<void> loadFromCache() async {
    try {
      final cached = _storageService.getJson(_cacheKey);
      if (cached != null && cached['data'] is List) {
        final list = (cached['data'] as List)
            .map((e) => Room.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        if (list.isNotEmpty && _rooms.isEmpty) {
          _rooms = list;
          _applyFilters();
          _lastUpdate = DateTime.now();
          notifyListeners();
          unawaited(_notificationService.syncRooms(_rooms));
        }
      }
    } catch (_) {
      // cache rusak — abaikan, biarkan loadRooms yang isi
    }
  }

  Future<void> loadRooms() async {
    // Hanya tampilkan spinner jika belum ada data (cache kosong).
    _isLoading = _rooms.isEmpty;
    _hasError = false;
    notifyListeners();

    try {
      if (!_socketConnected) {
        await initSocket();
      }

      _rooms = await _roomRepository.getRooms();
      _applyFilters();
      _lastUpdate = DateTime.now();
      unawaited(_notificationService.syncRooms(_rooms));

      // Simpan ke cache untuk cold-start berikutnya
      try {
        await _storageService.setJson(_cacheKey, {
          'data': _rooms.map((r) => r.toJson()).toList(),
        });
      } catch (_) {}
    } catch (e) {
      _hasError = true;
      _errorMessage = e.toString();
      print('❌ Error loading rooms: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Manual refresh — dipakai tombol refresh di Dashboard.
  /// Jika [forcePoll] = true, backend dipaksa menarik data terbaru langsung
  /// dari semua device IoT sebelum daftar ruangan dimuat ulang.
  Future<void> refresh({bool forcePoll = true}) async {
    if (_isRefreshing) return;

    _isRefreshing = true;
    notifyListeners();

    try {
      List<Room>? freshRooms;
      if (forcePoll) {
        try {
          final res = await _apiService.forceRefresh();
          if (res is Map && res['success'] == true && res['rooms'] is List) {
            freshRooms = (res['rooms'] as List)
                .map((json) => Room.fromJson(Map<String, dynamic>.from(json)))
                .toList();
          }
        } catch (_) {}
      }
      _rooms = _applyPendingVisibility(
        freshRooms ?? await _roomRepository.getRooms(),
      );
      _hasError = false;
      _errorMessage = '';
      _applyFilters();
      _lastUpdate = DateTime.now();
      unawaited(_notificationService.syncRooms(_rooms));

      try {
        await _storageService.setJson(_cacheKey, {
          'data': _rooms.map((r) => r.toJson()).toList(),
        });
      } catch (_) {}
    } catch (e) {
      _hasError = true;
      _errorMessage = e.toString();
    } finally {
      _isRefreshing = false;
      notifyListeners();
    }
  }

  /// Reload senyap — dipanggil saat ada perubahan struktur atau koneksi pulih.
  /// Tidak menampilkan spinner, hanya notify bila ada perubahan.
  Future<void> _refreshSilently() async {
    try {
      final newRooms = _applyPendingVisibility(
        await _roomRepository.getRooms(),
      );

      bool hasChanges = false;
      bool structureOrVisibilityChanged = newRooms.length != _rooms.length;
      if (newRooms.length != _rooms.length) {
        hasChanges = true;
      } else {
        for (int i = 0; i < newRooms.length; i++) {
          if (newRooms[i].id != _rooms[i].id ||
              newRooms[i].isVisibleOnDashboard !=
                  _rooms[i].isVisibleOnDashboard) {
            structureOrVisibilityChanged = true;
          }
          if (newRooms[i].id != _rooms[i].id ||
              newRooms[i].name != _rooms[i].name ||
              newRooms[i].buildingName != _rooms[i].buildingName ||
              newRooms[i].currentAQI != _rooms[i].currentAQI ||
              newRooms[i].isVisibleOnDashboard !=
                  _rooms[i].isVisibleOnDashboard ||
              newRooms[i].updatedAt != _rooms[i].updatedAt) {
            hasChanges = true;
          }
          if (hasChanges && structureOrVisibilityChanged) {
            break;
          }
        }
      }

      final hadError = _hasError;
      if (hasChanges || hadError) {
        _rooms = newRooms;
        _hasError = false;
        _errorMessage = '';
        _applyFilters();
        _lastUpdate = DateTime.now();
        notifyListeners();
        if (structureOrVisibilityChanged) {
          unawaited(_notificationService.syncRooms(_rooms));
        }

        try {
          await _storageService.setJson(_cacheKey, {
            'data': _rooms.map((r) => r.toJson()).toList(),
          });
        } catch (_) {}

        print('✅ RoomProvider sync updated ${_rooms.length} rooms');
      }
    } catch (e) {
      print('❌ Error during silent refresh: $e');
    }
  }

  void _applyFilters() {
    _validateSelectedBuilding();

    List<Room> result = _rooms
        .where((room) =>
            room.isVisibleOnDashboard &&
            _preferenceService.isRoomVisible(room.id))
        .toList();

    if (_selectedBuilding != 'Semua Gedung') {
      result = result.where((room) => room.buildingName == _selectedBuilding).toList();
    }

    if (_searchQuery.isNotEmpty) {
      final query = _searchQuery.toLowerCase();
      result = result.where((room) =>
        room.name.toLowerCase().contains(query) ||
        room.buildingName.toLowerCase().contains(query)
      ).toList();
    }

    switch (_sortBy) {
      case 'A-Z':
        result.sort((a, b) {
          final cmpBuilding = a.buildingName
              .toLowerCase()
              .compareTo(b.buildingName.toLowerCase());
          if (cmpBuilding != 0) return cmpBuilding;

          final cmpRoom =
              a.name.toLowerCase().compareTo(b.name.toLowerCase());
          if (cmpRoom != 0) return cmpRoom;

          return a.id.compareTo(b.id);
        });
        break;
      case 'Z-A':
        result.sort((a, b) {
          final cmpBuilding = b.buildingName
              .toLowerCase()
              .compareTo(a.buildingName.toLowerCase());
          if (cmpBuilding != 0) return cmpBuilding;

          final cmpRoom =
              b.name.toLowerCase().compareTo(a.name.toLowerCase());
          if (cmpRoom != 0) return cmpRoom;

          return b.id.compareTo(a.id);
        });
        break;
      case 'AQI Terbaik':
        result.sort((a, b) {
          final aV = a.currentAQI;
          final bV = b.currentAQI;
          if (aV == null && bV == null) return 0;
          if (aV == null) return 1; // null ditaruh di akhir
          if (bV == null) return -1;
          return aV.compareTo(bV);
        });
        break;
      case 'AQI Terburuk':
        result.sort((a, b) {
          final aV = a.currentAQI;
          final bV = b.currentAQI;
          if (aV == null && bV == null) return 0;
          if (aV == null) return 1;
          if (bV == null) return -1;
          return bV.compareTo(aV);
        });
        break;
    }

    _filteredRooms = result;
  }

  void updateBuildingFilter(String building) {
    _selectedBuilding = building;
    _applyFilters();
    notifyListeners();
  }

  void updateSort(String sortBy) {
    _sortBy = sortBy;
    _applyFilters();
    notifyListeners();
  }

  void updateSearchQuery(String query) {
    _searchQuery = query;
    _applyFilters();
    notifyListeners();
  }

  Map<String, List<Room>> get roomsByBuilding {
    final Map<String, List<Room>> result = {};

    for (final room in _filteredRooms) {
      final buildingName = room.buildingName;
      if (!result.containsKey(buildingName)) {
        result[buildingName] = [];
      }
      result[buildingName]!.add(room);
    }

    return result;
  }

  void clearFilters() {
    _selectedBuilding = 'Semua Gedung';
    _sortBy = 'A-Z';
    _searchQuery = '';
    _applyFilters();
    notifyListeners();
  }

  /// Kosongkan daftar ruangan di memori dan reset filter saat logout/ganti sesi
  /// agar ruangan tersembunyi dari sesi admin tidak bocor ke Mode Pengunjung.
  void clearSessionRooms() {
    _pendingVisibility.clear();
    _rooms = [];
    _filteredRooms = [];
    _lastUpdate = DateTime.now();
    _hasError = false;
    _errorMessage = '';
    _selectedBuilding = 'Semua Gedung';
    _sortBy = 'A-Z';
    _searchQuery = '';
    notifyListeners();
  }

  Room? getRoomById(String roomId) {
    try {
      return _rooms.firstWhere((room) => room.id == roomId);
    } catch (e) {
      return null;
    }
  }

  @override
  void dispose() {
    _preferenceService.removeListener(_onPreferencesChanged);
    _reloadTimer?.cancel();
    _connectionSubscription?.cancel();
    _dataSubscription?.cancel();
    _socketService.disconnect();
    super.dispose();
  }
}
