import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/colors.dart';
import '../../../core/services/room_preference_service.dart';
import '../../../core/utils/helpers.dart';
import '../../../data/models/room.dart';
import '../../providers/room_provider.dart';

class RoomPreferencesScreen extends StatefulWidget {
  const RoomPreferencesScreen({super.key});

  @override
  State<RoomPreferencesScreen> createState() => _RoomPreferencesScreenState();
}

class _RoomPreferencesScreenState extends State<RoomPreferencesScreen> {
  final TextEditingController _searchController = TextEditingController();
  final RoomPreferenceService _preferenceService = RoomPreferenceService();
  final Map<String, bool> _expandedBuildings = {};

  @override
  void initState() {
    super.initState();
    _preferenceService.init();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Widget _buildBoldSwitch({
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Switch(
      value: value,
      onChanged: onChanged,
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
    );
  }

  Map<String, List<Room>> _groupRoomsByBuilding(List<Room> rooms) {
    final grouped = <String, List<Room>>{};
    for (final room in rooms) {
      final bName = room.buildingName.trim().isEmpty
          ? 'Lainnya'
          : room.buildingName.trim();
      grouped.putIfAbsent(bName, () => []).add(room);
    }

    final sortedKeys = grouped.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    final sortedMap = <String, List<Room>>{};
    for (final key in sortedKeys) {
      final list = List<Room>.from(grouped[key]!)
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      sortedMap[key] = list;
    }
    return sortedMap;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Preferensi'),
        centerTitle: true,
      ),
      body: Consumer<RoomProvider>(
        builder: (context, roomProvider, _) {
          // Hanya menampilkan ruangan yang diizinkan tampil secara global oleh admin
          final allEligibleRooms = roomProvider.visibleRooms;

          return AnimatedBuilder(
            animation: _preferenceService,
            builder: (context, _) {
              final query = _searchController.text.trim().toLowerCase();
              final filteredRooms = query.isEmpty
                  ? allEligibleRooms
                  : allEligibleRooms.where((room) {
                      return room.name.toLowerCase().contains(query) ||
                          room.buildingName.toLowerCase().contains(query);
                    }).toList();

              final grouped = _groupRoomsByBuilding(filteredRooms);
              final totalRooms = allEligibleRooms.length;
              final activeRoomsCount = allEligibleRooms
                  .where((r) => _preferenceService.isRoomVisible(r.id))
                  .length;

              return Column(
                children: [
                  // Header kontrol: Notifikasi + Pencarian + Counter & Aksi Cepat
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    decoration: const BoxDecoration(
                      color: AppColors.surface,
                      border: Border(
                        bottom: BorderSide(color: AppColors.border),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Toggle Notifikasi Kualitas Udara
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: _preferenceService.notificationsEnabled
                                ? AppColors.primary.withOpacity(0.06)
                                : Colors.grey.withOpacity(0.07),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _preferenceService.notificationsEnabled
                                  ? AppColors.primary.withOpacity(0.25)
                                  : AppColors.border,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _preferenceService.notificationsEnabled
                                    ? Icons.notifications_active_outlined
                                    : Icons.notifications_off_outlined,
                                color: _preferenceService.notificationsEnabled
                                    ? AppColors.primary
                                    : AppColors.textHint,
                                size: 22,
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Notifikasi Kualitas Udara',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                        fontFamily: 'Inter',
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                   
                                  ],
                                ),
                              ),
                              _buildBoldSwitch(
                                value: _preferenceService.notificationsEnabled,
                                onChanged: (val) {
                                  _preferenceService
                                      .setNotificationsEnabled(val);
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Search bar
                        TextField(
                          controller: _searchController,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Cari gedung atau ruangan...',
                            prefixIcon: const Icon(Icons.search, size: 20),
                            suffixIcon: _searchController.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() {});
                                    },
                                  )
                                : null,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  const BorderSide(color: AppColors.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  const BorderSide(color: AppColors.border),
                            ),
                            filled: true,
                            fillColor: AppColors.background,
                          ),
                        ),
                        const SizedBox(height: 10),
                        // Tombol cepat Tampilkan Semua & Sembunyikan di bawah counter
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: totalRooms == 0 ||
                                        activeRoomsCount == totalRooms
                                    ? null
                                    : () {
                                        _preferenceService.setRoomsVisible(
                                          allEligibleRooms.map((r) => r.id),
                                          true,
                                        );
                                      },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.primary,
                                  side: BorderSide(
                                    color: totalRooms == 0 ||
                                            activeRoomsCount == totalRooms
                                        ? AppColors.border
                                        : AppColors.primary,
                                  ),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                child: const Text(
                                  'Tampilkan Semua',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton(
                                onPressed:
                                    totalRooms == 0 || activeRoomsCount == 0
                                        ? null
                                        : () {
                                            _preferenceService.setRoomsVisible(
                                              allEligibleRooms.map((r) => r.id),
                                              false,
                                            );
                                          },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.error,
                                  side: BorderSide(
                                    color: totalRooms == 0 ||
                                            activeRoomsCount == 0
                                        ? AppColors.border
                                        : AppColors.error,
                                  ),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                child: const Text(
                                  'Sembunyikan',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Daftar Gedung & Ruangan
                  Expanded(
                    child: totalRooms == 0
                        ? _buildEmptyState(
                            icon: Icons.meeting_room_outlined,
                            message:
                                'Belum ada ruangan yang tersedia untuk ditampilkan di dashboard.',
                          )
                        : grouped.isEmpty
                            ? _buildEmptyState(
                                icon: Icons.search_off,
                                message:
                                    'Tidak ada gedung atau ruangan yang cocok dengan "${_searchController.text.trim()}".',
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.all(16),
                                itemCount: grouped.length,
                                itemBuilder: (context, index) {
                                  final buildingName =
                                      grouped.keys.elementAt(index);
                                  final rooms = grouped[buildingName]!;
                                  return _buildBuildingCard(
                                    buildingName,
                                    rooms,
                                  );
                                },
                              ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildBuildingCard(String buildingName, List<Room> rooms) {
    final activeInBuilding =
        rooms.where((r) => _preferenceService.isRoomVisible(r.id)).length;
    final anyActive = activeInBuilding > 0;
    final isExpanded = _expandedBuildings[buildingName] ?? false;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border),
      ),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: ValueKey<String>(buildingName),
          initiallyExpanded: isExpanded,
          onExpansionChanged: (expanded) {
            setState(() {
              _expandedBuildings[buildingName] = expanded;
            });
          },
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          childrenPadding: const EdgeInsets.only(bottom: 8),
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: anyActive
                  ? AppColors.primary.withOpacity(0.1)
                  : Colors.grey.withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.location_city,
              size: 20,
              color: anyActive ? AppColors.primary : AppColors.textHint,
            ),
          ),
          title: Text(
            buildingName,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              fontFamily: 'Inter',
            ),
          ),
          subtitle: Text(
            '$activeInBuilding/${rooms.length} ruangan ditampilkan',
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
              fontFamily: 'Inter',
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildBoldSwitch(
                value: anyActive,
                onChanged: (val) {
                  _preferenceService.setRoomsVisible(
                    rooms.map((r) => r.id),
                    val,
                  );
                },
              ),
              AnimatedRotation(
                turns: isExpanded ? 0.5 : 0,
                duration: const Duration(milliseconds: 220),
                child: const Icon(
                  Icons.expand_more_rounded,
                  color: AppColors.textSecondary,
                  size: 24,
                ),
              ),
            ],
          ),
          children: [
            const Divider(height: 1, indent: 14, endIndent: 14),
            ...rooms.map(_buildRoomRow),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomRow(Room room) {
    final isVisible = _preferenceService.isRoomVisible(room.id);
    final aqi = room.currentAQI;
    final aqiColor = Helpers.getAQIColor(aqi);
    final aqiLabel = Helpers.getAQILabel(aqi);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: Icon(
        Icons.meeting_room_outlined,
        size: 20,
        color: isVisible ? AppColors.primary : AppColors.textHint,
      ),
      title: Text(
        room.name,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: isVisible ? AppColors.textPrimary : AppColors.textHint,
          fontFamily: 'Inter',
        ),
      ),
      subtitle: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: aqiColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            'ISPU ${Helpers.formatAQI(aqi)} • $aqiLabel',
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary,
              fontFamily: 'Inter',
            ),
          ),
        ],
      ),
      trailing: _buildBoldSwitch(
        value: isVisible,
        onChanged: (val) {
          _preferenceService.setRoomVisible(room.id, val);
        },
      ),
      onTap: () {
        _preferenceService.setRoomVisible(room.id, !isVisible);
      },
    );
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String message,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 56, color: Colors.grey),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14.5,
                color: Colors.grey,
                height: 1.45,
                fontFamily: 'Inter',
              ),
            ),
          ],
        ),
      ),
    );
  }
}