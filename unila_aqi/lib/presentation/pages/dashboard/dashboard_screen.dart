import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:unila_aqi/core/services/socket_service.dart';
import 'package:unila_aqi/core/services/server_status_service.dart';
import '../../../data/models/room.dart';
import '../../../presentation/providers/room_provider.dart';
import '../../../presentation/providers/auth_provider.dart';
import '../../../presentation/widgets/common/drawer.dart';
import '../../../presentation/widgets/common/building_section.dart';
import '../../../presentation/pages/room/room_detail_screen.dart';
import '../../../core/utils/helpers.dart';
import '../../../core/constants/colors.dart';
import '../../../core/services/session_guard_service.dart';
import '../../pages/info/aqi_info_screen.dart';
import '../preferences/room_preferences_screen.dart';
import '../../../presentation/widgets/common/server_status_indicator.dart';

class DashboardScreen extends StatefulWidget {
  final bool isAdminMode;

  const DashboardScreen({
    super.key,
    this.isAdminMode = false,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _searchController = TextEditingController();

  final ServerStatusService _serverStatusService = ServerStatusService();
  bool _wasOffline = false;
  bool _isMounted = false;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _isMounted = true;

    // Delay initialization to avoid setState during build
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isMounted) return;

      // Sinkronkan search field dengan state provider.
      final roomProvider = Provider.of<RoomProvider>(context, listen: false);
      if (roomProvider.searchQuery.isNotEmpty) {
        _searchController.text = roomProvider.searchQuery;
      }

      _wasOffline =
          !(_serverStatusService.status.value ?? SocketService().isConnected);
      _serverStatusService.status.addListener(_onServerStatusChanged);

      _loadInitialData();
    });
  }

  void _onServerStatusChanged() {
    if (!_isMounted) return;
    final online = _serverStatusService.status.value;
    if (online == null) return;

    if (!online) {
      _wasOffline = true;
      return;
    }

    final roomProvider = Provider.of<RoomProvider>(context, listen: false);
    final needsRecovery =
        _wasOffline || (roomProvider.hasError && roomProvider.allRooms.isEmpty);

    if (needsRecovery) {
      _wasOffline = false;
      _handleAutoRecover();
    }
  }

  Future<void> _handleAutoRecover() async {
    if (!_isMounted || _isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      final roomProvider = Provider.of<RoomProvider>(context, listen: false);
      await roomProvider.refresh(forcePoll: false);
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  @override
  void dispose() {
    _isMounted = false;
    _serverStatusService.status.removeListener(_onServerStatusChanged);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    if (!_isMounted) return;

    final roomProvider = Provider.of<RoomProvider>(context, listen: false);

    // 1) Tampilkan cache dulu (instant, tanpa spinner)
    await roomProvider.loadFromCache();
    if (!_isMounted) return;

    // 2) Fetch dari server
    try {
      await roomProvider.loadRooms();
    } catch (_) {
      // sudah ditangani di provider
    }
    if (!_isMounted) return;

    // 3) Tangani state pasca-fetch
    if (roomProvider.hasError) {
      final isNetwork = Helpers.isNetworkError(roomProvider.errorMessage);

      if (roomProvider.allRooms.isEmpty) {
        if (isNetwork) {
          Helpers.showServerError(context);
        } else {
          Helpers.showSnackBar(
            context,
            'Gagal memuat data ruangan',
            isError: true,
          );
        }
      } else {
        if (isNetwork) {
          Helpers.showOfflineCacheNotice(context);
        }
      }
    }
  }

  Future<void> _handleManualRefresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      await _refreshData();
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _refreshData() async {
    if (!_isMounted) return;

    final roomProvider = Provider.of<RoomProvider>(context, listen: false);

    try {
      await roomProvider.refresh();
    } catch (e) {
      if (_isMounted) {
        if (Helpers.isNetworkError(e)) {
          if (roomProvider.allRooms.isNotEmpty) {
            Helpers.showOfflineCacheNotice(context);
          } else {
            Helpers.showServerError(context);
          }
        } else {
          Helpers.showSnackBar(
            context,
            Helpers.extractBackendMessage(e, fallback: 'Gagal memuat data ruangan'),
            isError: true,
          );
        }
      }
      return;
    }

    // Cek provider error juga (refresh menangkap error secara internal)
    if (_isMounted && roomProvider.hasError) {
      final isNet = Helpers.isNetworkError(roomProvider.errorMessage);
      if (isNet) {
        if (roomProvider.allRooms.isNotEmpty) {
          Helpers.showOfflineCacheNotice(context);
        } else {
          Helpers.showServerError(context);
        }
      } else {
        Helpers.showSnackBar(
          context,
          Helpers.extractBackendMessage(
            roomProvider.errorMessage,
            fallback: 'Gagal memuat data ruangan',
          ),
          isError: true,
        );
      }
    }
  }

  void _handleRoomTap(Room room) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => RoomDetailScreen(room: room),
      ),
    );
  }

  // FIXED: sebelumnya tidak ada try-catch → unhandled exception saat server
  // mati. Sekarang: error di-log, navigasi tetap dijalankan di `finally`.
  void _handleLogout() async {
    final confirmed = await SessionGuardService.showLogoutConfirmationDialog(
      context,
      message: widget.isAdminMode
          ? 'Apakah Anda yakin ingin keluar dari akun ini?'
          : 'Apakah Anda yakin ingin keluar dari mode pengunjung?',
    );
    if (!confirmed || !mounted) return;

    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final roomProvider = Provider.of<RoomProvider>(context, listen: false);

      await authProvider.logout();

      // bersihkan state filter ruangan agar tidak "bocor" ke sesi berikutnya
      roomProvider.clearFilters();
    } catch (e) {
      debugPrint('❌ Logout error: $e');
    } finally {
      if (mounted) {
        Navigator.pushNamedAndRemoveUntil(context, '/', (route) => false);
      }
    }
  }

  void _handlePreferencesTap() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const RoomPreferencesScreen(),
      ),
    );
  }

  void _handleHelpTap() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const AQIInfoScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final roomProvider = Provider.of<RoomProvider>(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
          _scaffoldKey.currentState!.closeDrawer();
          return;
        }
        SystemNavigator.pop();
      },
      child: Scaffold(
        key: _scaffoldKey,
        appBar: AppBar(
        title: const Text('JTE Air Quality Index'),
        centerTitle: true,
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
            onPressed: _isRefreshing
                ? null
                : () {
                    ServerStatusIndicator.checkNow();
                    _handleManualRefresh();
                  },
            splashRadius: 20,
            tooltip: 'Refresh',
          ),
        ],
      ),
      drawer: AppDrawer(
        isAdmin: widget.isAdminMode,
        onDashboardTap: () => Navigator.pop(context),
        onBuildingsTap: () {
          Navigator.pushNamed(context, '/admin/buildings');
        },
        onRoomsTap: () {
          Navigator.pushNamed(context, '/admin/rooms');
        },
        onDevicesTap: () {
          Navigator.pushNamed(context, '/admin/iot-devices');
        },
        onAdminUsersTap: () {
          Navigator.pop(context);
          Navigator.pushNamed(context, '/admin/users');
        },
        onProfileTap: () {
          Navigator.pushNamed(context, '/admin/profile');
        },
        onPreferencesTap: _handlePreferencesTap,
        onHelpTap: _handleHelpTap,
        onLogoutTap: _handleLogout,
      ),
      body: CustomScrollView(
        slivers: [
          // Search and Filter Section
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  // Search Bar
                  TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: '🔍 Search...',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                roomProvider.updateSearchQuery('');
                              },
                            )
                          : null,
                    ),
                    onChanged: (value) {
                      roomProvider.updateSearchQuery(value);
                    },
                  ),
                  const SizedBox(height: 16),
                  // Filter Row
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: _buildBuildingDropdown(roomProvider),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: _buildSortDropdown(roomProvider),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // Loading State — hanya jika belum ada data sama sekali dan bukan sedang error
          if ((roomProvider.isLoading || roomProvider.isRefreshing) &&
              roomProvider.allRooms.isEmpty &&
              !roomProvider.hasError)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.only(bottom: 96),
                  child: CircularProgressIndicator(),
                ),
              ),
            )
          // Error State — hanya jika data ruangan memang kosong (bukan karena disembunyikan di Preferensi/filter)
          else if (roomProvider.hasError && roomProvider.allRooms.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: AnimatedOpacity(
                  opacity: roomProvider.isRefreshing ? 0.55 : 1.0,
                  duration: const Duration(milliseconds: 150),
                  child: Padding(
                    // Kompensasi tinggi search + filter di atas agar posisi visual
                    // lebih tepat berada di tengah layar smartphone.
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 96),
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
                          'Tidak dapat memuat data ruangan',
                          style: Theme.of(context).textTheme.titleLarge,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          Helpers.friendlyErrorMessage(roomProvider.errorMessage),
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
                ),
              ),
            )
          // Empty State
          else if (roomProvider.rooms.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  // Kompensasi tinggi search + filter di atas agar posisi visual
                  // pas di tengah layar secara vertikal.
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 96),
                  child: Builder(
                    builder: (context) {
                      final hasSearch = roomProvider.searchQuery.trim().isNotEmpty;
                      final hasBuildingFilter =
                          roomProvider.selectedBuilding != 'Semua Gedung';
                      final hasFilter = hasSearch || hasBuildingFilter;

                      final IconData icon;
                      if (hasSearch) {
                        icon = Icons.search_off;
                      } else if (hasBuildingFilter) {
                        icon = Icons.filter_alt_off_outlined;
                      } else if (roomProvider.hasHiddenRoomsByPreference) {
                        icon = Icons.visibility_off_outlined;
                      } else {
                        icon = Icons.meeting_room_outlined;
                      }

                      final String message;
                      if (hasSearch && hasBuildingFilter) {
                        message =
                            'Tidak ada ruangan atau gedung yang cocok dengan\n'
                            '"${roomProvider.searchQuery.trim()}"\n'
                            'di ${roomProvider.selectedBuilding}';
                      } else if (hasSearch) {
                        message =
                            'Tidak ada ruangan atau gedung yang cocok dengan\n'
                            '"${roomProvider.searchQuery.trim()}"';
                      } else if (hasBuildingFilter) {
                        message =
                            'Tidak ada ruangan di gedung\n'
                            '"${roomProvider.selectedBuilding}"';
                      } else if (roomProvider.hasHiddenRoomsByPreference) {
                        message =
                            'Semua ruangan sedang disembunyikan\ndi Preferensi';
                      } else {
                        message = 'Belum ada data ruangan';
                      }

                      return Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 64, color: Colors.grey),
                          const SizedBox(height: 16),
                          Text(
                            message,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              color: Colors.grey,
                              height: 1.5,
                            ),
                          ),
                          if (hasFilter) ...[
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: () {
                                roomProvider.clearFilters();
                                _searchController.clear();
                              },
                              icon: const Icon(Icons.refresh, size: 18),
                              label: const Text('Reset Filter & Pencarian'),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ),
            )
          // Data State — tetap tampil walau refresh error
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final buildingEntries =
                      roomProvider.roomsByBuilding.entries.toList();
                  final buildingName = buildingEntries[index].key;
                  final rooms = buildingEntries[index].value;

                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: BuildingSection(
                      buildingName: buildingName,
                      rooms: rooms,
                      onRoomTap: _handleRoomTap,
                    ),
                  );
                },
                childCount: roomProvider.roomsByBuilding.length,
              ),
            ),
        ],
      ),
      ),
    );
  }

  Widget _buildBuildingDropdown(RoomProvider roomProvider) {
    // Remove duplicates from building list
    final uniqueBuildings = roomProvider.buildings.toSet().toList();

    // Pastikan value selalu ada di items
    String selectedValue = roomProvider.selectedBuilding;
    if (!uniqueBuildings.contains(selectedValue)) {
      selectedValue = 'Semua Gedung';

      // Sinkronkan juga ke provider agar konsisten
      WidgetsBinding.instance.addPostFrameCallback((_) {
        roomProvider.updateBuildingFilter('Semua Gedung');
      });
    }

    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: selectedValue,
        isExpanded: true,
        icon: const Icon(Icons.arrow_drop_down),
        onChanged: (value) {
          if (value != null) {
            roomProvider.updateBuildingFilter(value);
          }
        },
        items: uniqueBuildings.map((building) {
          return DropdownMenuItem(
            value: building,
            child: Text(building, overflow: TextOverflow.ellipsis),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSortDropdown(RoomProvider roomProvider) {
    const sortOptions = ['A-Z', 'Z-A', 'AQI Terbaik', 'AQI Terburuk'];
    final selectedSort =
        sortOptions.contains(roomProvider.sortBy) ? roomProvider.sortBy : 'A-Z';

    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: selectedSort,
        isExpanded: true,
        icon: const Icon(Icons.arrow_drop_down),
        onChanged: (value) {
          if (value != null) {
            roomProvider.updateSort(value);
          }
        },
        items: const [
          DropdownMenuItem(
            value: 'A-Z',
            child: Text('A-Z'),
          ),
          DropdownMenuItem(
            value: 'Z-A',
            child: Text('Z-A'),
          ),
          DropdownMenuItem(
            value: 'AQI Terbaik',
            child: Text('AQI Terbaik'),
          ),
          DropdownMenuItem(
            value: 'AQI Terburuk',
            child: Text('AQI Terburuk'),
          ),
        ],
      ),
    );
  }
}

