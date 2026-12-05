import 'dart:async';
import 'package:flutter/material.dart';
import 'package:unila_aqi/core/constants/colors.dart';
import 'package:unila_aqi/core/services/api_service.dart';
import 'package:unila_aqi/core/services/socket_service.dart';
import 'package:unila_aqi/core/services/server_status_service.dart';
import 'package:unila_aqi/core/utils/helpers.dart';
import 'package:unila_aqi/data/models/room.dart';
import 'package:unila_aqi/data/models/room_realtime.dart';
import 'package:unila_aqi/data/repositories/room_repository.dart';
import 'package:unila_aqi/presentation/widgets/chart/daily_history_chart.dart';
import 'package:unila_aqi/presentation/widgets/chart/history_chart.dart';
import '../../widgets/common/server_status_indicator.dart';
import 'package:unila_aqi/presentation/widgets/chart/monthly_trend_chart.dart';

enum _RecSeverity { normal, warning, danger }

class RoomDetailScreen extends StatefulWidget {
  final Room room;

  const RoomDetailScreen({
    super.key,
    required this.room,
  });

  @override
  State<RoomDetailScreen> createState() => _RoomDetailScreenState();
}

class _RoomDetailScreenState extends State<RoomDetailScreen> {
  final ApiService _apiService = ApiService();
  final SocketService _socketService = SocketService();
  final ServerStatusService _serverStatusService = ServerStatusService();
  final RoomRepository _roomRepository = RoomRepository();

  final GlobalKey<HistoryChartState> _historyKey =
      GlobalKey<HistoryChartState>();
  final GlobalKey<DailyHistoryChartState> _dailyHistoryKey =
      GlobalKey<DailyHistoryChartState>();
  final GlobalKey<MonthlyTrendChartState> _monthlyTrendKey =
      GlobalKey<MonthlyTrendChartState>();

  String? _lastNotificationMessage;
  DateTime? _lastNotificationTime;

  bool _isRefreshing = false;
  bool _isMounted = false;
  late Room _currentRoomData;

  StreamSubscription<Map<String, dynamic>>? _dataSubscription;
  StreamSubscription<bool>? _connectionSubscription;
  bool _wasDisconnected = false;

  @override
  void initState() {
    super.initState();
    _isMounted = true;
    _currentRoomData = widget.room;

    _subscribeRealtime();
  }

  // ============================================================
  // REALTIME — tanpa timer, update datang dari socket
  // ============================================================
  void _subscribeRealtime() {
    // Jika masuk halaman dalam kondisi sudah offline, tandai agar begitu
    // internet/server menyala langsung auto-refresh ISPU, partikel, & 3 chart.
    _wasDisconnected =
        !(_serverStatusService.status.value ?? _socketService.isConnected);

    if (!_socketService.isConnected && !_socketService.isConnecting) {
      _socketService.connect();
    }

    _dataSubscription = _socketService.dataStream.listen(_onRealtimeEvent);

    _connectionSubscription =
        _socketService.connectionStream.listen(_handleConnectivityRecovered);

    _serverStatusService.status.addListener(_onServerStatusChanged);
  }

  void _onServerStatusChanged() {
    final online = _serverStatusService.status.value;
    if (online == null) return;
    _handleConnectivityRecovered(online);
  }

  void _handleConnectivityRecovered(bool online) {
    if (!_isMounted) return;
    if (!online) {
      _wasDisconnected = true;
      return;
    }
    if (_wasDisconnected) {
      // Koneksi / server pulih: sinkronkan ISPU, partikel, sekaligus ketiga chart.
      _wasDisconnected = false;
      _refreshData(refreshCharts: true);
    }
  }

  void _onRealtimeEvent(Map<String, dynamic> event) {
    if (!_isMounted) return;

    final raw = event['data'];
    if (raw is! Map) return;
    final data = Map<String, dynamic>.from(raw);

    // Hanya proses event untuk ruangan ini.
    if (RoomRealtime.roomIdOf(data) != widget.room.id) return;

    final type = event['type'];

    if (type == 'dashboard-update') {
      // Perubahan data sensor.
      final snap = RoomRealtime.snapshotOf(data);
      if (snap == null) {
        _refreshData();
        return;
      }
      _applyRoomUpdate(RoomRealtime.merge(_currentRoomData, snap));
    } else if (type == 'dashboard-room-updated') {
      // Perubahan metadata (nama, gedung, device).
      final snap = RoomRealtime.snapshotOf(data);
      if (snap == null) {
        _refreshData();
        return;
      }

      final previous = _currentRoomData;
      final merged = RoomRealtime.merge(previous, snap);
      _applyRoomUpdate(merged);

      if (merged.name != previous.name) {
        _showNotification(
          'Nama ruangan diperbarui: ${previous.name} -> ${merged.name}',
          'info',
        );
      } else if (merged.buildingName != previous.buildingName) {
        _showNotification(
          'Nama gedung diperbarui: ${merged.buildingName}',
          'info',
        );
      }
    }
  }

  void _applyRoomUpdate(Room updated) {
    if (!_isMounted) return;
    setState(() => _currentRoomData = updated);
  }

  @override
  void dispose() {
    _isMounted = false;
    _dataSubscription?.cancel();
    _connectionSubscription?.cancel();
    _serverStatusService.status.removeListener(_onServerStatusChanged);
    super.dispose();
  }

  void _showNotification(String message, String type) {
    if (!_isMounted) return;

    // Throttling: cegah pesan yang sama muncul berulang dalam 10 detik
    final now = DateTime.now();
    if (_lastNotificationMessage == message &&
        _lastNotificationTime != null &&
        now.difference(_lastNotificationTime!).inSeconds < 10) {
      return;
    }
    _lastNotificationMessage = message;
    _lastNotificationTime = now;

    Color backgroundColor;
    IconData icon;

    switch (type) {
      case 'warning':
        backgroundColor = Colors.orange.withOpacity(0.9);
        icon = Icons.warning_rounded;
        break;
      case 'error':
        backgroundColor = Colors.red.withOpacity(0.9);
        icon = Icons.error_rounded;
        break;
      case 'success':
        backgroundColor = Colors.green.withOpacity(0.9);
        icon = Icons.check_circle_rounded;
        break;
      default:
        backgroundColor = Colors.blue.withOpacity(0.9);
        icon = Icons.info_rounded;
    }

    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(icon, color: Colors.white, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: backgroundColor,
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  /// Fetch data terbaru dari server — dipakai manual refresh & sinkronisasi
  /// setelah koneksi pulih. Jika [forceUpdate] = true (tombol refresh AppBar),
  /// backend langsung menarik data terbaru dari device IoT ruangan ini.
  Future<void> _refreshData({
    bool forceUpdate = false,
    bool refreshCharts = false,
  }) async {
    if (!_isMounted || _isRefreshing) return;

    setState(() => _isRefreshing = true);

    try {
      final roomFuture = () async {
        Room? freshRoom;
        if (forceUpdate) {
          try {
            final res = await _apiService.forceRefreshRoom(widget.room.id);
            if (res is Map && res['success'] == true && res['data'] is Map) {
              freshRoom = Room.fromJson(Map<String, dynamic>.from(res['data']));
            }
          } catch (_) {}
        }
        freshRoom ??= await _roomRepository.getRoomById(widget.room.id);
        if (_isMounted) {
          setState(() {
            _currentRoomData = freshRoom!;
          });
        }
      }();

      if (refreshCharts) {
        await Future.wait([
          roomFuture,
          if (_historyKey.currentState != null)
            _historyKey.currentState!.refresh(),
          if (_dailyHistoryKey.currentState != null)
            _dailyHistoryKey.currentState!.refresh(),
          if (_monthlyTrendKey.currentState != null)
            _monthlyTrendKey.currentState!.refresh(),
        ]);
      } else {
        await roomFuture;
      }
    } catch (e) {
      if (_isMounted) {
        if (Helpers.isNetworkError(e)) {
          Helpers.showServerError(context);
        } else {
          Helpers.showSnackBar(
            context,
            'Gagal refresh data ruangan',
            isError: true,
          );
        }
      }
    } finally {
      if (_isMounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  // ------------------------------------------------------------
  // UI BUILDING METHODS
  // ------------------------------------------------------------

  Widget _buildAQICard() {
    final aqi = _currentRoomData.currentAQI;
    final aqiColor = Helpers.getAQIColor(aqi);
    final aqiLabel = Helpers.getAQILabel(aqi);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: aqiColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'INDEKS KUALITAS UDARA',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withOpacity(0.9),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'AQI',
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.white.withOpacity(0.8),
                    ),
                  ),
                ],
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.sensors_rounded,
                      size: 12,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 4),
                    const Text(
                      'IoT',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    Helpers.formatAQI(aqi),
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        aqiLabel.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildParameterCard(
    String label,
    String value,
    String status,
    Color color, {
    bool isDominant = false,
  }) {
    final badgeIconColor =
        color.computeLuminance() > 0.5 ? const Color(0xFFB45309) : color;

    return Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.white.withOpacity(0.9),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      status,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                      maxLines: 1,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (isDominant)
            Positioned(
              top: 8,
              right: 8,
              child: Tooltip(
                message: 'Polutan dominan penentu ISPU',
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.18),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Icon(
                      Icons.priority_high_rounded,
                      size: 15,
                      color: badgeIconColor,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Baris parameter dinamis — hanya parameter yang tersedia (non-null)
  /// yang ditampilkan. Cell disusun 3-kolom, dengan filler untuk menjaga
  /// alignment tetap konsisten meski jumlahnya bukan kelipatan 3.
  Widget _buildParameterRows() {
    final data = _currentRoomData.currentData;
    final dominantPollutant = Helpers.getDominantPollutant(data);
    final cells = <Widget>[];

    String formatCardValue(double? v, String suffix, {bool newline = false}) {
      if (v == null || v.isNaN || v.isInfinite || v < 0) return '-';
      final formatted = Helpers.formatSensorValue(v);
      return newline ? '$formatted\n$suffix' : '$formatted$suffix';
    }

    if (data.hasPM25) {
      cells.add(_buildParameterCard(
        'PM2.5',
        formatCardValue(data.pm25, 'μg/m³', newline: true),
        Helpers.getPM25Status(data.pm25),
        Helpers.getPM25Color(data.pm25),
        isDominant: dominantPollutant == 'pm25',
      ));
    }
    if (data.hasPM10) {
      cells.add(_buildParameterCard(
        'PM10',
        formatCardValue(data.pm10, 'μg/m³', newline: true),
        Helpers.getPM10Status(data.pm10),
        Helpers.getPM10Color(data.pm10),
        isDominant: dominantPollutant == 'pm10',
      ));
    }
    if (data.hasCO) {
      cells.add(_buildParameterCard(
        'CO',
        formatCardValue(data.co, 'µg/m³', newline: true),
        Helpers.getCOStatus(data.co),
        Helpers.getCOColor(data.co),
        isDominant: dominantPollutant == 'co',
      ));
    }
    if (data.hasSO2) {
      cells.add(_buildParameterCard(
        'SO2',
        formatCardValue(data.so2, 'µg/m³', newline: true),
        Helpers.getSO2Status(data.so2),
        Helpers.getSO2Color(data.so2),
        isDominant: dominantPollutant == 'so2',
      ));
    }
    if (data.hasO3) {
      cells.add(_buildParameterCard(
        'O3',
        formatCardValue(data.o3, 'µg/m³', newline: true),
        Helpers.getO3Status(data.o3),
        Helpers.getO3Color(data.o3),
        isDominant: dominantPollutant == 'o3',
      ));
    }
    if (data.hasNO2) {
      cells.add(_buildParameterCard(
        'NO2',
        formatCardValue(data.no2, 'µg/m³', newline: true),
        Helpers.getNO2Status(data.no2),
        Helpers.getNO2Color(data.no2),
        isDominant: dominantPollutant == 'no2',
      ));
    }
    if (data.hasTemperature) {
      cells.add(_buildParameterCard(
        'SUHU',
        formatCardValue(data.temperature, '°C'),
        Helpers.getTemperatureStatus(data.temperature),
        Helpers.getTemperatureColor(data.temperature),
      ));
    }
    if (data.hasHumidity) {
      cells.add(_buildParameterCard(
        'KELEMBABAN',
        formatCardValue(data.humidity, '%'),
        Helpers.getHumidityStatus(data.humidity),
        Helpers.getHumidityColor(data.humidity),
      ));
    }

    if (cells.isEmpty) return const SizedBox.shrink();

    final rows = <Widget>[];
    for (int i = 0; i < cells.length; i += 3) {
      final rowChildren = <Widget>[];
      for (int j = 0; j < 3; j++) {
        if (j > 0) rowChildren.add(const SizedBox(width: 12));
        if (i + j < cells.length) {
          rowChildren.add(Expanded(child: cells[i + j]));
        } else {
          rowChildren.add(const Expanded(child: SizedBox()));
        }
      }
      rows.add(Row(children: rowChildren));
      if (i + 3 < cells.length) rows.add(const SizedBox(height: 12));
    }
    return Column(children: rows);
  }

  Widget _buildHealthRecommendations() {
    final recommendations =
        Helpers.getDetailedRecommendations(_currentRoomData);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.health_and_safety_rounded,
                color: Colors.blue,
                size: 18,
              ),
              SizedBox(width: 6),
              Text(
                'REKOMENDASI KESEHATAN',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...recommendations.map(_buildRecommendationItem),
        ],
      ),
    );
  }

  Widget _buildRecommendationItem(String text) {
    _RecSeverity _recommendationSeverity(String text) {
      final data = _currentRoomData.currentData;
      final aqi = _currentRoomData.currentAQI;

      // --- NO DATA ---
      if (text.startsWith('BELUM ADA DATA') ||
          text.startsWith('Perangkat belum mengirimkan') ||
          text.startsWith('Jika kondisi ini berlangsung lama')) {
        return _RecSeverity.warning;
      }

      // --- AQI ---
      if (text.startsWith('AQI:')) {
        if (aqi == null || aqi < 0) return _RecSeverity.warning;
        if (aqi <= 50) return _RecSeverity.normal;
        if (aqi <= 100) return _RecSeverity.warning;
        return _RecSeverity.danger;
      }

      // --- PM2.5 (Permen LHK P.14/2020) ---
      if (text.startsWith('PM2.5:')) {
        final v = data.pm25;
        if (v == null) return _RecSeverity.normal;
        if (v < 0) return _RecSeverity.warning;
        if (v <= 15.5) return _RecSeverity.normal;
        if (v <= 55.4) return _RecSeverity.warning;
        return _RecSeverity.danger;
      }

      // --- PM10 ---
      if (text.startsWith('PM10:')) {
        final v = data.pm10;
        if (v == null) return _RecSeverity.normal;
        if (v < 0) return _RecSeverity.warning;
        if (v <= 50) return _RecSeverity.normal;
        if (v <= 150) return _RecSeverity.warning;
        return _RecSeverity.danger;
      }

      // --- CO ---
      if (text.startsWith('CO:')) {
        final v = data.co;
        if (v == null) return _RecSeverity.normal;
        if (v < 0) return _RecSeverity.warning;
        if (v <= 4000) return _RecSeverity.normal;
        if (v <= 8000) return _RecSeverity.warning;
        return _RecSeverity.danger;
      }

      // --- SO2 (Permen LHK P.14/2020) ---
      if (text.startsWith('SO2:')) {
        final v = data.so2;
        if (v == null) return _RecSeverity.normal;
        if (v < 0) return _RecSeverity.warning;
        if (v <= 52) return _RecSeverity.normal;
        if (v <= 180) return _RecSeverity.warning;
        return _RecSeverity.danger;
      }

      // --- O3 ---
      if (text.startsWith('O3:')) {
        final v = data.o3;
        if (v == null) return _RecSeverity.normal;
        if (v < 0) return _RecSeverity.warning;
        if (v <= 120) return _RecSeverity.normal;
        if (v <= 235) return _RecSeverity.warning;
        return _RecSeverity.danger;
      }

      // --- NO2 ---
      if (text.startsWith('NO2:')) {
        final v = data.no2;
        if (v == null) return _RecSeverity.normal;
        if (v < 0) return _RecSeverity.warning;
        if (v <= 80) return _RecSeverity.normal;
        if (v <= 200) return _RecSeverity.warning;
        return _RecSeverity.danger;
      }

      // --- Suhu ---
      if (text.startsWith('Suhu:')) {
        final t = data.temperature;
        if (t == null) return _RecSeverity.normal;
        if (t < 0) return _RecSeverity.warning;
        if (t < 20.5) return _RecSeverity.danger;
        if (t < 22.8) return _RecSeverity.warning;
        if (t < 25.8) return _RecSeverity.normal;
        if (t <= 27.1) return _RecSeverity.warning;
        return _RecSeverity.danger;
      }

      // --- Kelembaban ---
      if (text.startsWith('Kelembaban:')) {
        final h = data.humidity;
        if (h == null) return _RecSeverity.normal;
        if (h < 0) return _RecSeverity.warning;
        if (h < 40) return _RecSeverity.danger;
        if (h <= 60) return _RecSeverity.normal;
        return _RecSeverity.danger;
      }

      return _RecSeverity.normal;
    }

    final severity = _recommendationSeverity(text);

    final IconData icon;
    final Color iconColor;
    switch (severity) {
      case _RecSeverity.warning:
        icon = Icons.warning_amber_rounded;
        iconColor = Colors.amber.shade700;
        break;
      case _RecSeverity.danger:
        icon = Icons.warning_amber_rounded;
        iconColor = Colors.red;
        break;
      case _RecSeverity.normal:
        icon = Icons.arrow_right;
        iconColor = Colors.grey;
        break;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: iconColor),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 15,
                fontWeight: FontWeight.w400,
                color: Colors.black,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoomInfoHeader() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Colors.grey.shade50],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.shade200, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
            spreadRadius: -2,
          ),
          BoxShadow(
            color: Colors.blue.withOpacity(0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Colors.blue.shade400, Colors.blue.shade600],
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.blue.withOpacity(0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(
              Icons.meeting_room_rounded,
              size: 28,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _currentRoomData.name,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.location_on_rounded,
                      size: 16,
                      color: Colors.blueGrey.shade400,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _currentRoomData.buildingName,
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.blueGrey.shade700,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.update_rounded,
                      size: 14,
                      color: Colors.blueGrey.shade400,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Diperbarui ${Helpers.formatLastUpdateWithDate(_currentRoomData.currentData.updatedAt)}',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.blueGrey.shade600,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
          splashRadius: 20,
        ),
        title: const Text(
          'Detail Ruangan',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        centerTitle: true,
        elevation: 0,
        backgroundColor: Colors.white,
        actions: [
          const ServerStatusIndicator(),
          IconButton(
            icon: _isRefreshing
                ? SizedBox(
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
                    _refreshData(forceUpdate: true, refreshCharts: true);
                  },
            splashRadius: 20,
          ),
        ],
      ),
      backgroundColor: const Color(0xFFF8FAFC),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildRoomInfoHeader(),
            const SizedBox(height: 16),
            _buildAQICard(),
            const SizedBox(height: 16),
            _buildParameterRows(),
            const SizedBox(height: 24),
            _buildHealthRecommendations(),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.timeline, color: Colors.blue, size: 18),
                      const SizedBox(width: 6),
                      const Text(
                        'GRAFIK HISTORIS 24 JAM',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => _historyKey.currentState?.refresh(),
                        icon: const Icon(Icons.refresh, size: 20),
                        tooltip: 'Refresh grafik',
                        splashRadius: 20,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  HistoryChart(
                    key: _historyKey,
                    roomId: _currentRoomData.id,
                    roomName: _currentRoomData.name,
                    buildingName: _currentRoomData.buildingName,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            DailyHistoryChart(
              key: _dailyHistoryKey,
              roomId: _currentRoomData.id,
            ),
            const SizedBox(height: 16),
            MonthlyTrendChart(
              key: _monthlyTrendKey,
              roomId: _currentRoomData.id,
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}