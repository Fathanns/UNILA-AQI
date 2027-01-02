import 'dart:async';
  import 'package:flutter/material.dart';
  import 'package:provider/provider.dart';
  import '../../providers/room_provider.dart';
  import '../../../data/repositories/room_repository.dart';
  import '../../../data/repositories/building_repository.dart';
  import '../../../data/models/room.dart';
  import '../../../data/models/room_realtime.dart';
  import '../../../data/models/building.dart';
  import '../../../core/utils/helpers.dart';
  import '../../../core/utils/concurrency_conflict.dart';
  import '../../../core/constants/colors.dart';
  import '../../../core/services/storage_service.dart';
  import '../../../core/services/socket_service.dart';
  import '../../../core/services/api_service.dart';
  import '../../../data/repositories/iot_device_repository.dart';
  import '../../../data/models/iot_device.dart';
  import '../../../core/services/server_status_service.dart';
  import '../../widgets/common/server_status_indicator.dart';
  import '../../widgets/common/downward_dropdown.dart';
  import '../../../data/models/change_history.dart';
  import 'change_history_screen.dart';

  class RoomManagementScreen extends StatefulWidget {
    const RoomManagementScreen({super.key});

    @override
    State<RoomManagementScreen> createState() => _RoomManagementScreenState();
  }

  class _RoomManagementScreenState extends State<RoomManagementScreen> {
    final RoomRepository _roomRepository = RoomRepository();
    final BuildingRepository _buildingRepository = BuildingRepository();
    final SocketService _socketService = SocketService();
    final ApiService _apiService = ApiService();
    final StorageService _storage = StorageService();
    final TextEditingController _searchController = TextEditingController();
    final FocusNode _searchFocusNode = FocusNode();

    static const String _cacheKey = 'cache_rooms';
    static const Duration _reloadDebounce = Duration(milliseconds: 1200);

    List<Room> _rooms = [];
    List<Room> _filteredRooms = [];
    List<Building> _buildings = [];
    String _selectedBuildingFilter = 'Semua Gedung';
    final ServerStatusService _serverStatusService = ServerStatusService();
    bool _wasOffline = false;
    bool _isLoading = false;
    bool _hasError = false;
    bool _isRefreshing = false;
  final Map<String, bool> _pendingVisibility = {};
    bool _wasDisconnected = false;
    String _errorMessage = '';

    Timer? _reloadTimer;
    StreamSubscription<Map<String, dynamic>>? _dataSubscription;
    StreamSubscription<bool>? _connectionSubscription;

    List<String> get _availableBuildings {
      final set = <String>{'Semua Gedung'};
      for (final b in _buildings) {
        final name = b.name.trim();
        if (name.isNotEmpty) set.add(name);
      }
      for (final r in _rooms) {
        final name = r.buildingName.trim();
        if (name.isNotEmpty) set.add(name);
      }
      if (set.length <= 1) return set.toList();
      final rest = set.toList().sublist(1)
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      return ['Semua Gedung', ...rest];
    }

    @override
    void initState() {
      super.initState();
      _wasOffline =
          !(_serverStatusService.status.value ?? _socketService.isConnected);
      _serverStatusService.status.addListener(_onServerStatusChanged);
      _loadCacheThenFetch();
      _subscribeRealtime();
    }

    // ============================================================
    // REALTIME — tanpa timer, semua update datang dari socket
    // ============================================================
    void _subscribeRealtime() {
      if (!_socketService.isConnected && !_socketService.isConnecting) {
        _socketService.connect();
      }

      _dataSubscription = _socketService.dataStream.listen(_onRealtimeEvent);

      _connectionSubscription = _socketService.connectionStream.listen((connected) {
        if (!mounted) return;
        if (!connected) {
          _wasDisconnected = true;
          return;
        }
        if (_wasDisconnected) {
          // Koneksi pulih: sinkronkan sekali untuk event yang terlewat.
          _wasDisconnected = false;
          _scheduleReload();
        }
      });
    }

    void _onRealtimeEvent(Map<String, dynamic> event) {
      if (!mounted) return;

      final raw = event['data'];
      if (raw is! Map) return;
      final data = Map<String, dynamic>.from(raw);

      switch (event['type']) {
        case 'dashboard-update':
          _applyTelemetry(data);
          break;
        case 'dashboard-room-updated':
          final snap = RoomRealtime.snapshotOf(data);
          final id = RoomRealtime.roomIdOf(data);
          final action = data['action']?.toString();
          if (snap != null && id != null) {
            final idx = _rooms.indexWhere((r) => r.id == id);
            if (idx != -1) {
              final safeSnap = Map<String, dynamic>.from(snap);
              if (_pendingVisibility.containsKey(id)) {
                safeSnap['isVisibleOnDashboard'] = _pendingVisibility[id];
              }
              _rooms[idx] = RoomRealtime.merge(_rooms[idx], safeSnap);
              _filterRooms();
              _saveRoomsCache();
            }
          }
          // Untuk toggle visibilitas cukup update in-place tanpa reload penuh
          // agar tidak terjadi race condition / switch berkedip.
          if (action != 'visibility-updated') {
            _scheduleReload();
          }
          break;
        case 'room-deleted':
          final id = RoomRealtime.roomIdOf(data);
          if (id == null) return;
          _rooms.removeWhere((r) => r.id == id);
          _filterRooms();
          _saveRoomsCache();
          break;
        case 'iot-device-updated':
          final action = data['action']?.toString();
          final rawDevice = data['device'];
          final deviceMap =
              rawDevice is Map ? Map<String, dynamic>.from(rawDevice) : null;
          final deviceId =
              (data['deviceId'] ?? deviceMap?['id'] ?? deviceMap?['_id'])
                  ?.toString();
          if (deviceId != null && deviceId.isNotEmpty) {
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
              _filterRooms();
              _saveRoomsCache();
            }
          }
          break;
        case 'building-updated':
          final action = data['action']?.toString();
          final bId = data['buildingId']?.toString();
          final oldName = data['oldName']?.toString();
          final newName = data['name']?.toString();
          if (action != 'deleted' &&
              bId != null &&
              newName != null &&
              newName.isNotEmpty) {
            bool changed = false;
            for (int i = 0; i < _rooms.length; i++) {
              if (_rooms[i].buildingId == bId &&
                  _rooms[i].buildingName != newName) {
                _rooms[i] =
                    RoomRealtime.merge(_rooms[i], {'buildingName': newName});
                changed = true;
              }
            }
            if (oldName != null && _selectedBuildingFilter == oldName) {
              _selectedBuildingFilter = newName;
            }
            if (changed) {
              _filterRooms();
              _saveRoomsCache();
            }
          }
          _scheduleReload();
          break;
        case 'admin-users-updated':
          if (data['nameChanged'] == true) {
            _scheduleReload();
          }
          break;
      }
    }

    void _applyTelemetry(Map<String, dynamic> data) {
      final id = RoomRealtime.roomIdOf(data);
      if (id == null) return;

      final snap = RoomRealtime.snapshotOf(data);
      final idx = _rooms.indexWhere((r) => r.id == id);

      if (snap == null || idx == -1) {
        _scheduleReload();
        return;
      }

      _rooms[idx] = RoomRealtime.merge(_rooms[idx], snap);
      _filterRooms();
    }

    void _scheduleReload() {
      _reloadTimer?.cancel();
      _reloadTimer = Timer(_reloadDebounce, () {
        if (mounted) _loadData();
      });
    }

    void _onServerStatusChanged() {
      if (!mounted) return;
      final online = _serverStatusService.status.value;
      if (online == null) return;

      if (!online) {
        _wasOffline = true;
        return;
      }

      if (_wasOffline || (_hasError && _rooms.isEmpty)) {
        _wasOffline = false;
        _handleAutoRecover();
      }
    }

    Future<void> _handleAutoRecover() async {
      if (!mounted || _isRefreshing) return;
      setState(() => _isRefreshing = true);
      try {
        await _loadData();
      } finally {
        if (mounted) setState(() => _isRefreshing = false);
      }
    }

    @override
    void dispose() {
      _serverStatusService.status.removeListener(_onServerStatusChanged);
      _reloadTimer?.cancel();
      _dataSubscription?.cancel();
      _connectionSubscription?.cancel();
      _searchController.dispose();
      _searchFocusNode.dispose();
      super.dispose();
    }

    Future<void> _loadCacheThenFetch() async {
      Map<String, dynamic>? cached;
      try {
        cached = _storage.getJson(_cacheKey);
      } catch (_) {
        cached = null;
      }

      if (cached != null && cached['data'] is List) {
        try {
          final list = (cached['data'] as List)
              .map((e) =>
                  Room.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
          if (mounted) {
            setState(() {
              _rooms = list;
            });
          }
        } catch (_) {}
      }

      if (cached != null && cached['buildings'] is List) {
        try {
          final bList = (cached['buildings'] as List)
              .map((e) =>
                  Building.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
          if (mounted) {
            setState(() {
              _buildings = bList;
            });
          }
        } catch (_) {}
      }

      _filterRooms();
      await _loadData();
    }

    Future<void> _loadData() async {
      setState(() {
        _isLoading = _rooms.isEmpty && !_hasError;
      });

      try {
        final List<Object> results = await Future.wait([
          _roomRepository.getRooms(),
          _buildingRepository.getBuildings(),
        ]);

        final List<Room> rooms = results[0] as List<Room>;
        final List<Building> buildings = results[1] as List<Building>;

        if (!mounted) return;

        final mergedRooms = _pendingVisibility.isEmpty
            ? rooms
            : rooms.map((r) {
                if (_pendingVisibility.containsKey(r.id)) {
                  return RoomRealtime.merge(r, {
                    'isVisibleOnDashboard': _pendingVisibility[r.id],
                  });
                }
                return r;
              }).toList();

        setState(() {
          _rooms = mergedRooms;
          _buildings = buildings;
          _hasError = false;
          _errorMessage = '';
        });

        _filterRooms();

        try {
          await _storage.setJson(_cacheKey, {
            'data': rooms.map((r) => r.toJson()).toList(),
            'buildings': buildings.map((b) => b.toJson()).toList(),
          });
        } catch (_) {}
      } catch (e) {
        if (!mounted) return;

        if (Helpers.isNetworkError(e)) {
          if (_rooms.isNotEmpty) {
            Helpers.showOfflineCacheNotice(context);
          } else {
            Helpers.showServerError(context);
          }
        } else {
          Helpers.showSnackBar(
            context,
            'Gagal memuat data ruangan',
            isError: true,
          );
        }

        if (_rooms.isEmpty) {
          setState(() {
            _hasError = true;
            _errorMessage = Helpers.friendlyErrorMessage(e);
          });
        }
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }

    Future<void> _handleManualRefresh() async {
      if (_isRefreshing) return;
      setState(() => _isRefreshing = true);

      try {
        ServerStatusIndicator.checkNow();
        try {
          // Memaksa backend membaca semua device sekarang. Hasilnya tetap
          // masuk ke UI lewat event socket, bukan lewat timer.
          await _apiService.forceRefresh();
        } catch (_) {}
        await _loadData();
      } finally {
        if (mounted) setState(() => _isRefreshing = false);
      }
    }

    void _filterRooms() {
      if (!_availableBuildings.contains(_selectedBuildingFilter)) {
        _selectedBuildingFilter = 'Semua Gedung';
      }

      List<Room> filtered = _rooms;

      if (_selectedBuildingFilter != 'Semua Gedung') {
        filtered = filtered
            .where((room) => room.buildingName == _selectedBuildingFilter)
            .toList();
      }

      if (_searchController.text.isNotEmpty) {
        final query = _searchController.text.toLowerCase();
        filtered = filtered
            .where((room) =>
                room.name.toLowerCase().contains(query) ||
                room.buildingName.toLowerCase().contains(query))
            .toList();
      }

      // Kelompokkan per gedung (alfabetis), lalu nama ruangan (alfabetis).
      filtered = List<Room>.from(filtered)
        ..sort((a, b) {
          final cmpBuilding =
              a.buildingName.toLowerCase().compareTo(b.buildingName.toLowerCase());
          if (cmpBuilding != 0) return cmpBuilding;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });

      if (mounted) {
        setState(() => _filteredRooms = filtered);
      } else {
        _filteredRooms = filtered;
      }
    }

    Future<void> _deleteRoom(String roomId) async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text(
            'Hapus Ruangan',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              fontFamily: 'Inter',
            ),
          ),
          content: const Text(
            'Apakah Anda yakin ingin menghapus ruangan ini?',
            textAlign: TextAlign.justify,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              fontFamily: 'Inter',
            ),
          ),
          actions: [
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Batal',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.error,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Hapus',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );

      if (confirmed != true) return;

      try {
        await _roomRepository.deleteRoom(roomId);
        await _loadData();
        if (!mounted) return;
        Helpers.showSnackBar(context, 'Ruangan berhasil dihapus');
      } catch (e) {
        if (!mounted) return;
        if (Helpers.isNetworkError(e)) {
          Helpers.showServerError(context);
        } else {
          final msg = Helpers.extractBackendMessage(
            e,
            fallback: 'Gagal menghapus ruangan. Silakan coba lagi.',
          );
          Helpers.showSnackBar(context, msg, isError: true);
        }
      }
    }

    void _navigateToAddRoom() {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => AddEditRoomScreen(
            buildings: _buildings,
            onRoomSaved: _loadData,
          ),
        ),
      );
    }

    void _navigateToEditRoom(Room room) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => AddEditRoomScreen(
            room: room,
            buildings: _buildings,
            onRoomSaved: _loadData,
          ),
        ),
      );
    }

    String? _getStaleDurationText(Room room) {
      final lastUpdate = room.currentData.updatedAt.toLocal();
      final diff = DateTime.now().difference(lastUpdate);

      if (diff.inMinutes <= 5) return null;
      if (diff.inMinutes < 60) return '${diff.inMinutes} menit';
      if (diff.inHours < 24) return '${diff.inHours} jam';
      return '${diff.inDays} hari';
    }

    // ============================================================
    // WIDGETS — selaras dengan Profil Admin
    // ============================================================

    Widget _buildHeaderCard() {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: AppColors.primaryGradient,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withOpacity(0.25),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.25),
                shape: BoxShape.circle,
                border: Border.all(
                    color: Colors.white.withOpacity(0.5), width: 3),
              ),
              child: const Icon(Icons.meeting_room,
                  size: 44, color: Colors.white),
            ),
            const SizedBox(height: 16),
            const Text(
              'Kelola Ruangan',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                fontFamily: 'Inter',
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.25),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '${_rooms.length} RUANGAN TERDAFTAR',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  letterSpacing: 1,
                  fontFamily: 'Inter',
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _navigateToAddRoom,
                icon: const Icon(Icons.add, size: 18, color: Colors.white),
                label: const Text(
                  'TAMBAH RUANGAN',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'Inter',
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side:
                      const BorderSide(color: Colors.white, width: 1.5),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    Widget _buildSearchCard() {
      return Container(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              onTapOutside: (_) => _searchFocusNode.unfocus(),
              decoration: InputDecoration(
                hintText: 'Cari ruangan...',
                prefixIcon: const Icon(Icons.search,
                    size: 20, color: AppColors.textHint),
                filled: true,
                fillColor: AppColors.surface,
                hoverColor: Colors.transparent,
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          _filterRooms();
                        },
                      )
                    : null,
              ),
              onChanged: (value) => _filterRooms(),
            ),
            const SizedBox(height: 10),
            _buildBuildingFilterDropdown(),
          ],
        ),
      );
    }

  Widget _buildBuildingFilterDropdown() {
    final uniqueBuildings = _availableBuildings.toSet().toList();
    if (uniqueBuildings.isEmpty) {
      uniqueBuildings.add('Semua Gedung');
    }

    final selectedBuilding = uniqueBuildings.contains(_selectedBuildingFilter)
        ? _selectedBuildingFilter
        : (uniqueBuildings.contains('Semua Gedung')
            ? 'Semua Gedung'
            : uniqueBuildings.first);

    return DownwardDropdown<String>(
      value: selectedBuilding,
      items: uniqueBuildings,
      backgroundColor: AppColors.surface,
      borderRadius: 10,
      leadingIcon: const Icon(
        Icons.filter_alt_outlined,
        size: 16,
        color: AppColors.textHint,
      ),
      onChanged: (value) {
        setState(() {
          _selectedBuildingFilter = value;
          _filterRooms();
        });
      },
    );
  }

  Future<void> _saveRoomsCache() async {
    try {
      await _storage.setJson(_cacheKey, {
        'data': _rooms.map((r) => r.toJson()).toList(),
        'buildings': _buildings.map((b) => b.toJson()).toList(),
      });
    } catch (_) {}
  }

  Future<void> _toggleRoomVisibility(Room room, bool newValue) async {
    if (_pendingVisibility.containsKey(room.id)) return;

    final roomProvider = Provider.of<RoomProvider>(context, listen: false);
    _pendingVisibility[room.id] = newValue;
    final idx = _rooms.indexWhere((r) => r.id == room.id);
    if (idx != -1) {
      _rooms[idx] = RoomRealtime.merge(_rooms[idx], {
        'isVisibleOnDashboard': newValue,
      });
    }
    _filterRooms();

    // Sinkronkan ke Dashboard secara instan (0 ms) agar tetap akurat meski
    // pengguna langsung menekan tombol Back sebelum request HTTP selesai.
    roomProvider.setRoomVisibilityLocally(room.id, newValue, pending: true);

    try {
      final updated =
          await _roomRepository.updateRoomVisibility(room.id, newValue);
      _pendingVisibility.remove(room.id);
      roomProvider.setRoomVisibilityLocally(
        updated.id,
        updated.isVisibleOnDashboard,
        pending: false,
      );

      final updatedIdx = _rooms.indexWhere((r) => r.id == updated.id);
      if (updatedIdx != -1) {
        _rooms[updatedIdx] = updated;
      }
      await _saveRoomsCache();

      if (!mounted) return;
      _filterRooms();
      Helpers.showSnackBar(
        context,
        newValue
            ? '${room.name} ditampilkan di dashboard'
            : '${room.name} disembunyikan dari dashboard',
      );
    } catch (e) {
      _pendingVisibility.remove(room.id);
      // Revert optimistic update di Dashboard maupun list lokal jika gagal
      roomProvider.setRoomVisibilityLocally(room.id, !newValue, pending: false);
      final revertIdx = _rooms.indexWhere((r) => r.id == room.id);
      if (revertIdx != -1) {
        _rooms[revertIdx] = RoomRealtime.merge(_rooms[revertIdx], {
          'isVisibleOnDashboard': !newValue,
        });
      }
      await _saveRoomsCache();

      if (!mounted) return;
      _filterRooms();
      if (Helpers.isNetworkError(e)) {
        Helpers.showServerError(context);
      } else {
        Helpers.showSnackBar(
          context,
          Helpers.extractBackendMessage(
            e,
            fallback: 'Gagal mengubah tampilan ruangan di dashboard',
          ),
          isError: true,
        );
      }
    }
  }

    Widget _buildRoomCard(Room room) {
      final aqi = room.currentAQI;
      final aqiColor = Helpers.getAQIColor(aqi);
      final aqiLabel = Helpers.getAQILabel(aqi);
      final staleDuration = _getStaleDurationText(room);

      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header row
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.meeting_room,
                      size: 24,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          room.name,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                            fontFamily: 'Inter',
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            const Icon(Icons.location_on,
                                size: 11, color: AppColors.textHint),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                room.buildingName,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textHint,
                                  fontFamily: 'Inter',
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: aqiColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          Helpers.formatAQI(aqi),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.05,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            aqiLabel,
                            style: const TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // Sumber data ruangan — tampilkan NAMA device yang dikaitkan.
              const SizedBox(height: 12),
              _buildDeviceBadge(room),

              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.calendar_today,
                      size: 12, color: AppColors.textHint),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Dibuat: ${Helpers.formatDateTime(room.createdAt.toLocal())}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textHint,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(Icons.edit_calendar_outlined,
                      size: 12, color: AppColors.textHint),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Diedit Terakhir: ${room.lastEditedAt != null ? Helpers.formatDateTime(room.lastEditedAt!.toLocal()) : '-'}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textHint,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(Icons.person_outline,
                      size: 12, color: AppColors.textHint),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Diedit oleh: ${(room.lastEditedBy != null && room.lastEditedBy!.trim().isNotEmpty) ? room.lastEditedBy : '-'}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textHint,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ChangeHistoryScreen(
                          entityType: ChangeHistoryEntityType.room,
                          entityId: room.id,
                          entityName: room.name,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.history_rounded, size: 16),
                  label: const Text(
                    'Historis Perubahan',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      fontFamily: 'Inter',
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: BorderSide(color: AppColors.primary.withOpacity(0.35)),
                    backgroundColor: AppColors.primary.withOpacity(0.04),
                    minimumSize: const Size(double.infinity, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),

              // Toggle tampilkan/sembunyikan ruangan di Dashboard (global)
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Tampilkan di Dashboard',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ),
                  Switch(
                    value: room.isVisibleOnDashboard,
                    activeColor: Colors.white,
                    activeTrackColor: AppColors.primary,
                    inactiveThumbColor: Colors.white,
                    inactiveTrackColor: Colors.grey.shade400,
                    trackOutlineColor: WidgetStateProperty.resolveWith((states) {
                      if (states.contains(WidgetState.selected)) {
                        return AppColors.primary;
                      }
                      return Colors.grey.shade600;
                    }),
                    trackOutlineWidth: const WidgetStatePropertyAll(1.5),
                    onChanged: _pendingVisibility.containsKey(room.id)
                        ? null
                        : (val) => _toggleRoomVisibility(room, val),
                  ),
                ],
              ),

              // Stale warning
              if (staleDuration != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.orange.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: Colors.orange.withOpacity(0.5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded,
                          color: Colors.orange, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Data belum diperbarui selama $staleDuration',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Colors.orange,
                            fontWeight: FontWeight.w600,
                            fontFamily: 'Inter',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 12),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildCardAction(
                        icon: Icons.edit_outlined,
                        label: 'Edit',
                        color: AppColors.primary,
                        onTap: () => _navigateToEditRoom(room),
                      ),
                    ),
                    Container(width: 1, height: 24, color: AppColors.border),
                    Expanded(
                      child: _buildCardAction(
                        icon: Icons.delete_outline,
                        label: 'Hapus',
                        color: AppColors.error,
                        onTap: () => _deleteRoom(room.id),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    /// Badge sumber data ruangan.
    /// Menampilkan NAMA device IoT yang dikaitkan dengan ruangan ini.
    Widget _buildDeviceBadge(Room room) {
      final hasDevice = room.hasDeviceLink;
      final accent = hasDevice ? Colors.blue : Colors.orange;
      final textColor = hasDevice ? Colors.blue[700]! : Colors.orange[800]!;

      return Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: accent.withOpacity(0.1),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: accent.withOpacity(0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                hasDevice ? Icons.sensors : Icons.sensors_off,
                size: 14,
                color: accent,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  room.deviceLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                    fontFamily: 'Inter',
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget _buildCardAction({
      required IconData icon,
      required String label,
      required Color color,
      required VoidCallback onTap,
    }) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding:
              const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: color,
                  fontFamily: 'Inter',
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget _buildErrorState() {
      final isNetwork = Helpers.isNetworkError(_errorMessage);

      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 72,
                color: AppColors.textHint,
              ),
              const SizedBox(height: 16),
              Text(
                'Tidak dapat memuat data',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                isNetwork
                    ? 'Tidak dapat terhubung ke server.\nPeriksa koneksi internet Anda atau coba beberapa saat lagi.'
                    : 'Terjadi kesalahan saat memuat data.\nSilakan coba lagi.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget _buildEmptyState() {
      final hasSearch = _searchController.text.trim().isNotEmpty;
      final hasFilter = _selectedBuildingFilter != 'Semua Gedung';

      String message;
      if (hasSearch && hasFilter) {
        message =
            'Tidak ada ruangan yang cocok dengan\n"${_searchController.text.trim()}"\ndi $_selectedBuildingFilter';
      } else if (hasSearch) {
        message =
            'Tidak ada ruangan yang cocok dengan\n"${_searchController.text.trim()}"';
      } else if (hasFilter) {
        message = 'Tidak ada ruangan di\n"$_selectedBuildingFilter"';
      } else {
        message = 'Belum ada ruangan terdaftar';
      }

      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                hasSearch
                    ? Icons.search_off
                    : (hasFilter
                        ? Icons.filter_alt_off_outlined
                        : Icons.meeting_room_outlined),
                size: 64,
                color: AppColors.textHint,
              ),
              const SizedBox(height: 16),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  color: AppColors.textSecondary,
                  height: 1.5,
                  fontFamily: 'Inter',
                ),
              ),
              if (hasSearch || hasFilter) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () {
                    _searchController.clear();
                    _selectedBuildingFilter = 'Semua Gedung';
                    _filterRooms();
                  },
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Reset Filter & Pencarian'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    @override
    Widget build(BuildContext context) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Kelola Ruangan'),
          actions: [
            const ServerStatusIndicator(),
            IconButton(
              icon: _isRefreshing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    )
                  : const Icon(
                      Icons.refresh_rounded,
                      size: 22,
                      color: AppColors.textSecondary,
                    ),
              onPressed: _isRefreshing ? null : _handleManualRefresh,
              splashRadius: 20,
              tooltip: 'Refresh',
            ),
          ],
        ),
        body: ListView(
          children: [
            _buildHeaderCard(),
            _buildSearchCard(),
            if (_isLoading && _rooms.isEmpty)
              const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_hasError && _rooms.isEmpty)
              SizedBox(
                height: MediaQuery.of(context).size.height * 0.6,
                child: AnimatedOpacity(
                  opacity: _isRefreshing ? 0.55 : 1.0,
                  duration: const Duration(milliseconds: 150),
                  child: _buildErrorState(),
                ),
              )
            else if (_filteredRooms.isEmpty)
              SizedBox(
                height: MediaQuery.of(context).size.height * 0.6,
                child: _buildEmptyState(),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Column(
                  children:
                      _filteredRooms.map(_buildRoomCard).toList(),
                ),
              ),
          ],
        ),
      );
    }
  }

  // ============================================================
  // ADD / EDIT ROOM SCREEN — sumber data: device IoT
  // ============================================================
  class AddEditRoomScreen extends StatefulWidget {
    final Room? room;
    final List<Building> buildings;
    final VoidCallback onRoomSaved;

    const AddEditRoomScreen({
      super.key,
      this.room,
      required this.buildings,
      required this.onRoomSaved,
    });

    bool get isEditing => room != null;

    @override
    State<AddEditRoomScreen> createState() => _AddEditRoomScreenState();
  }

  class _AddEditRoomScreenState extends State<AddEditRoomScreen> {
    final _formKey = GlobalKey<FormState>();
    final _nameController = TextEditingController();
    final RoomRepository _roomRepository = RoomRepository();
    final BuildingRepository _buildingRepository = BuildingRepository();
    final IoTDeviceRepository _iotDeviceRepository = IoTDeviceRepository();

    Room? _currentRoom;
    late List<Building> _buildings;
    String? _selectedBuildingId;
    String? _selectedIotDeviceId;
    final ServerStatusService _serverStatusService = ServerStatusService();
    bool _isLoading = false;
    bool _isLoadingDevices = true;
    bool _devicesLoadError = false;
    List<IoTDevice> _iotDevices = [];

    @override
    void initState() {
      super.initState();
      _buildings = List<Building>.from(widget.buildings);

      if (widget.isEditing) {
        _currentRoom = widget.room;
        final room = _currentRoom!;
        _nameController.text = room.name;

        final buildingExists =
            _buildings.any((b) => b.id == room.buildingId);
        _selectedBuildingId = buildingExists ? room.buildingId : null;

        _selectedIotDeviceId = room.iotDeviceId;
        _nameController.addListener(_onFormChanged);
      }

      _serverStatusService.status.addListener(_onServerStatusChanged);
      _loadIoTDevices();
    }

    void _applyLatestRoom(Room latest) {
      setState(() {
        _currentRoom = latest;
        _nameController.text = latest.name;
        final buildingExists = _buildings.any((b) => b.id == latest.buildingId);
        _selectedBuildingId = buildingExists ? latest.buildingId : null;
        _selectedIotDeviceId = latest.iotDeviceId;
      });
    }

    void _onFormChanged() {
      if (mounted) setState(() {});
    }

    bool get _hasChanges {
      if (!widget.isEditing) return true;
      final room = _currentRoom ?? widget.room!;
      final initialBuildingId =
          _buildings.any((b) => b.id == room.buildingId)
              ? room.buildingId
              : null;
      final nameChanged = _nameController.text.trim() != room.name.trim();
      final buildingChanged = _selectedBuildingId != initialBuildingId;
      final deviceChanged = _selectedIotDeviceId != room.iotDeviceId;
      return nameChanged || buildingChanged || deviceChanged;
    }

    void _onServerStatusChanged() {
      if (!mounted) return;
      if (_serverStatusService.status.value == true &&
          _devicesLoadError &&
          !_isLoadingDevices) {
        setState(() {
          _isLoadingDevices = true;
          _devicesLoadError = false;
        });
        _loadIoTDevices();
      }
    }

    /// Gedung yang terpilih tapi tidak ada di daftar akan dianggap null,
    /// supaya Dropdown tidak crash saat gedung sudah dihapus / belum termuat.
    String? get _safeSelectedBuildingId {
      if (_selectedBuildingId == null) return null;
      final exists = _buildings.any((b) => b.id == _selectedBuildingId);
      return exists ? _selectedBuildingId : null;
    }

    /// Device yang terpilih tapi tidak ada di daftar akan dianggap null,
    /// supaya Dropdown tidak crash saat device sudah dihapus / belum termuat.
    String? get _safeSelectedIotDeviceId {
      if (_selectedIotDeviceId == null) return null;
      final exists = _iotDevices.any((d) => d.id == _selectedIotDeviceId);
      return exists ? _selectedIotDeviceId : null;
    }

    Future<void> _loadIoTDevices() async {
      try {
        final devices = await _iotDeviceRepository.getDevices();
        devices.sort((a, b) {
          final cmpName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          if (cmpName != 0) return cmpName;
          return a.id.compareTo(b.id);
        });
        if (!mounted) return;
        setState(() {
          _iotDevices = devices;
          _isLoadingDevices = false;
          _devicesLoadError = false;
        });
      } catch (e) {
        debugPrint('Error loading IoT devices: $e');
        if (mounted) {
          setState(() {
            _isLoadingDevices = false;
            _devicesLoadError = true;
          });
        }
      }
    }

    @override
    void dispose() {
      if (widget.isEditing) {
        _nameController.removeListener(_onFormChanged);
      }
      _serverStatusService.status.removeListener(_onServerStatusChanged);
      _nameController.dispose();
      super.dispose();
    }

    Future<void> _handleEditConflict(
      ConcurrentEditConflictException conflict,
    ) async {
      if (!mounted) return;
      final action = await showConcurrentEditConflictDialog(
        context,
        entityLabel: 'ruangan',
        conflict: conflict,
      );
      if (!mounted) return;

      if (action == ConflictDialogAction.reload) {
        try {
          final current = _currentRoom ?? widget.room!;
          final Room latest = conflict.latestData != null
              ? Room.fromJson(conflict.latestData!)
              : await _roomRepository.getRoomById(current.id);
          try {
            final freshBuildings = await _buildingRepository.getBuildings();
            if (mounted) {
              _buildings = freshBuildings;
            }
          } catch (_) {}
          await _loadIoTDevices();
          if (!mounted) return;
          _applyLatestRoom(latest);
          widget.onRoomSaved();
          Helpers.showSnackBar(
            context,
            'Data ruangan terbaru berhasil dimuat ulang',
          );
        } catch (reloadErr) {
          if (!mounted) return;
          Helpers.showSnackBar(
            context,
            Helpers.extractBackendMessage(
              reloadErr,
              fallback: 'Gagal memuat ulang data ruangan terbaru.',
            ),
            isError: true,
          );
        }
      } else if (action == ConflictDialogAction.close) {
        widget.onRoomSaved();
        if (mounted) Navigator.pop(context);
      }
    }

    Future<void> _saveRoom() async {
      if (!_formKey.currentState!.validate()) return;
      if (_safeSelectedBuildingId == null) {
        Helpers.showSnackBar(context, 'Pilih gedung terlebih dahulu',
            isError: true);
        return;
      }

      if (_safeSelectedIotDeviceId == null) {
        Helpers.showSnackBar(
            context, 'Pilih device IoT terlebih dahulu',
            isError: true);
        return;
      }

      setState(() => _isLoading = true);

      try {
        if (widget.isEditing) {
          final current = _currentRoom ?? widget.room!;
          final deviceChanged = _selectedIotDeviceId != current.iotDeviceId;

          await _roomRepository.updateRoom(
            id: current.id,
            name: _nameController.text.trim(),
            buildingId: _safeSelectedBuildingId!,
            iotDeviceId: _selectedIotDeviceId,
            expectedLastEditedAt: current.lastEditedAt,
            includeExpectedLastEditedAt: true,
          );

          if (!mounted) return;

          widget.onRoomSaved();

          final String message = _roomRepository.lastUpdateNoChanges
              ? 'Data ruangan sudah sesuai dengan versi terbaru'
              : (deviceChanged
                  ? 'Ruangan diperbarui. Data partikel device baru sedang dimuat…'
                  : 'Ruangan berhasil diperbarui');
          Helpers.showSnackBar(context, message);
        } else {
          await _roomRepository.createRoom(
            name: _nameController.text.trim(),
            buildingId: _safeSelectedBuildingId!,
            iotDeviceId: _selectedIotDeviceId,
          );
          if (!mounted) return;
          Helpers.showSnackBar(context, 'Ruangan berhasil ditambahkan');

          widget.onRoomSaved();
        }

        if (mounted) Navigator.pop(context);
      } on ConcurrentEditConflictException catch (conflict) {
        await _handleEditConflict(conflict);
      } catch (e) {
        if (!mounted) return;
        if (Helpers.isNetworkError(e)) {
          Helpers.showServerError(context);
        } else {
          final msg = Helpers.extractBackendMessage(
            e,
            fallback: 'Gagal menyimpan ruangan. Silakan coba lagi.',
          );
          Helpers.showSnackBar(context, msg, isError: true);
        }
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }

    Widget _buildDialogBuildingDropdown() {
      final sortedBuildings = List<Building>.from(_buildings)
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      final buildingLabels = <String, String>{};
      final buildingIds = <String>[];
      for (final building in sortedBuildings) {
        if (buildingLabels.containsKey(building.id)) continue;
        buildingLabels[building.id] = building.displayName;
        buildingIds.add(building.id);
      }

      return DownwardDropdown<String>(
        value: _safeSelectedBuildingId,
        items: buildingIds,
        hint: 'Pilih Gedung',
        labelBuilder: (id) => buildingLabels[id] ?? id,
        backgroundColor: Colors.white,
        borderColor: Colors.grey.shade300,
        borderRadius: 8,
        onChanged: (value) {
          setState(() => _selectedBuildingId = value);
        },
      );
    }

    Widget _buildDialogIotDeviceDropdown() {
      final deviceLabels = <String, String>{};
      final deviceIds = <String>[];
      for (final device in _iotDevices) {
        if (deviceLabels.containsKey(device.id)) continue;
        deviceLabels[device.id] = device.name;
        deviceIds.add(device.id);
      }

      return DownwardDropdown<String>(
        value: _safeSelectedIotDeviceId,
        items: deviceIds,
        hint: _isLoadingDevices
            ? 'Memuat daftar device...'
            : 'Pilih Device IoT',
        labelBuilder: (id) => deviceLabels[id] ?? id,
        backgroundColor: Colors.white,
        borderColor: Colors.grey.shade300,
        borderRadius: 8,
        onChanged: _isLoadingDevices
            ? null
            : (value) {
                setState(() => _selectedIotDeviceId = value);
              },
      );
    }

    @override
    Widget build(BuildContext context) {
      return Scaffold(
        appBar: AppBar(
          title:
              Text(widget.isEditing ? 'Edit Ruangan' : 'Tambah Ruangan'),
          actions: [
            if (_isLoading)
              const Padding(
                padding: EdgeInsets.all(16),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Nama Ruangan*',
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w500)),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    hintText: 'Contoh: H17, Lab Komputer, Ruang Baca',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Nama ruangan wajib diisi';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                const Text('Gedung*',
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w500)),
                const SizedBox(height: 8),
                _buildDialogBuildingDropdown(),
                if (_buildings.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Belum ada gedung terdaftar. Tambahkan gedung terlebih dahulu di menu Kelola Gedung.',
                      style: TextStyle(fontSize: 12, color: Colors.red),
                    ),
                  )
                else if (_safeSelectedBuildingId == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Gedung wajib dipilih',
                      style: TextStyle(fontSize: 12, color: Colors.red),
                    ),
                  ),
                const SizedBox(height: 16),
                const Text('Pilih Device IoT*',
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w500)),
                const SizedBox(height: 8),
                _buildDialogIotDeviceDropdown(),
                if (!_isLoadingDevices && _devicesLoadError)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Saat ini tidak bisa menampilkan device IoT yang tersedia, mohon periksa koneksi internet Anda atau coba beberapa saat lagi.',
                      style: TextStyle(fontSize: 12, color: Colors.red),
                    ),
                  )
                else if (!_isLoadingDevices && _iotDevices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Belum ada device IoT terdaftar. Tambahkan device terlebih dahulu di menu Kelola Device IoT.',
                      style: TextStyle(fontSize: 12, color: Colors.red),
                    ),
                  )
                else if (!_isLoadingDevices && _safeSelectedIotDeviceId == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Device IoT wajib dipilih sebagai sumber data',
                      style: TextStyle(fontSize: 12, color: Colors.red),
                    ),
                  ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: (_isLoading || !_hasChanges) ? null : _saveRoom,
                    style: ElevatedButton.styleFrom(
                      disabledBackgroundColor: Colors.grey.shade300,
                      disabledForegroundColor: Colors.grey.shade600,
                    ),
                    child: Text(
                      widget.isEditing
                          ? 'SIMPAN PERUBAHAN'
                          : 'SIMPAN RUANGAN',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
  }