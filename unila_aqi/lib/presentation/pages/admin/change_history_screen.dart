import 'dart:async';
import 'package:flutter/material.dart';
import 'package:unila_aqi/core/constants/colors.dart';
import 'package:unila_aqi/core/services/api_service.dart';
import 'package:unila_aqi/core/services/server_status_service.dart';
import 'package:unila_aqi/core/services/socket_service.dart';
import 'package:unila_aqi/core/services/storage_service.dart';
import 'package:unila_aqi/core/utils/helpers.dart';
import 'package:unila_aqi/data/models/change_history.dart';
import 'package:unila_aqi/presentation/widgets/common/server_status_indicator.dart';

class ChangeHistoryScreen extends StatefulWidget {
  final ChangeHistoryEntityType entityType;
  final String entityId;
  final String entityName;

  const ChangeHistoryScreen({
    super.key,
    required this.entityType,
    required this.entityId,
    required this.entityName,
  });

  @override
  State<ChangeHistoryScreen> createState() => _ChangeHistoryScreenState();
}

class _ChangeHistoryScreenState extends State<ChangeHistoryScreen> {
  final ApiService _apiService = ApiService();
  final SocketService _socketService = SocketService();
  final ServerStatusService _serverStatusService = ServerStatusService();
  final StorageService _storage = StorageService();
  final ScrollController _scrollController = ScrollController();

  // Warna biru yang sama dengan tombol "Batal" pada dialog logout
  static const Color _changedFieldDotColor = Color(0xFF0066CC);
  static const Duration _reloadDebounce = Duration(milliseconds: 500);

  StreamSubscription<Map<String, dynamic>>? _socketSubscription;
  StreamSubscription<bool>? _connectionSubscription;
  Timer? _reloadTimer;

  bool _isLoading = false;
  bool _hasError = false;
  bool _isRefreshing = false;
  bool _wasOffline = false;
  bool _wasDisconnected = false;
  bool _hasPoppedOnDelete = false;
  String _errorMessage = '';
  late String _entityName;
  List<ChangeHistoryEntry> _entries = [];

  String get _cacheKey =>
      '${StorageService.changeHistoryCachePrefix}${widget.entityType.apiValue}_${widget.entityId}';

  static const List<String> _indonesianDays = [
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu',
  ];

  static const List<String> _indonesianMonths = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];

  @override
  void initState() {
    super.initState();
    _entityName = widget.entityName;
    _wasOffline =
        !(_serverStatusService.status.value ?? _socketService.isConnected);
    _serverStatusService.status.addListener(_onServerStatusChanged);
    _loadCacheThenFetch();
    _subscribeRealtime();
  }

  @override
  void dispose() {
    _serverStatusService.status.removeListener(_onServerStatusChanged);
    _reloadTimer?.cancel();
    _socketSubscription?.cancel();
    _connectionSubscription?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _subscribeRealtime() {
    if (!_socketService.isConnected && !_socketService.isConnecting) {
      _socketService.connect();
    }

    _socketSubscription = _socketService.dataStream.listen((event) {
      if (!mounted) return;
      final type = event['type'];
      final data = event['data'];
      if (data is! Map) return;

      if (type == 'change-history-updated') {
        final eventEntityType = data['entityType']?.toString();
        final eventEntityId = data['entityId']?.toString();
        final action = data['action']?.toString();

        if (eventEntityType == widget.entityType.apiValue &&
            eventEntityId == widget.entityId) {
          if (action == 'deleted') {
            _storage.remove(_cacheKey);
            if (!_hasPoppedOnDelete && mounted) {
              _hasPoppedOnDelete = true;
              Helpers.showSnackBar(
                context,
                '${widget.entityType.displayLabel} ini telah dihapus.',
                isError: true,
              );
              Navigator.of(context).pop();
            }
            return;
          }
          _scheduleReload(scrollToBottom: true);
        }
      } else if (type == 'admin-users-updated') {
        if (data['nameChanged'] == true || data['action'] == 'updated') {
          _scheduleReload(scrollToBottom: false);
        }
      }
    });

    _connectionSubscription =
        _socketService.connectionStream.listen((connected) {
      if (!mounted) return;
      if (!connected) {
        _wasDisconnected = true;
        return;
      }
      if (_wasDisconnected) {
        _wasDisconnected = false;
        _scheduleReload(scrollToBottom: true);
      }
    });
  }

  void _scheduleReload({bool scrollToBottom = true}) {
    _reloadTimer?.cancel();
    _reloadTimer = Timer(_reloadDebounce, () {
      if (mounted) {
        _loadHistory(silent: true, scrollToBottom: scrollToBottom);
      }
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

    if (_wasOffline || (_hasError && _entries.isEmpty)) {
      _wasOffline = false;
      _handleAutoRecover();
    }
  }

  Future<void> _handleAutoRecover() async {
    if (!mounted || _isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      await _loadHistory(scrollToBottom: true);
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  /// Urutkan data kronologis dari paling lama (atas) ke paling baru (bawah).
  List<ChangeHistoryEntry> _sortOldestFirst(List<ChangeHistoryEntry> items) {
    final sorted = List<ChangeHistoryEntry>.from(items);
    sorted.sort((a, b) {
      if (a.isInitialCreate && !b.isInitialCreate) return -1;
      if (!a.isInitialCreate && b.isInitialCreate) return 1;
      final cmp = a.editedAt.compareTo(b.editedAt);
      if (cmp != 0) return cmp;
      return a.id.compareTo(b.id);
    });
    return sorted;
  }

  void _scrollToBottom({bool animate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent <= 0) return;

      if (animate) {
        _scrollController.animateTo(
          maxExtent,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      } else {
        _scrollController.jumpTo(maxExtent);
        // Pastikan setelah layout penuh (card dengan teks multi-baris) benar-benar di bawah
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scrollController.hasClients) return;
          final settledExtent = _scrollController.position.maxScrollExtent;
          if ((settledExtent - _scrollController.offset).abs() > 2) {
            _scrollController.jumpTo(settledExtent);
          }
        });
      }
    });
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
            .whereType<Map>()
            .map((e) =>
                ChangeHistoryEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        final cachedName = cached['entityName']?.toString().trim();

        if (mounted && list.isNotEmpty) {
          setState(() {
            _entries = _sortOldestFirst(list);
            if (cachedName != null && cachedName.isNotEmpty) {
              _entityName = cachedName;
            }
          });
          _scrollToBottom(animate: false);
        }
      } catch (_) {}
    }

    await _loadHistory(scrollToBottom: true);
  }

  Future<void> _saveHistoryCache() async {
    try {
      await _storage.setJson(_cacheKey, {
        'entityName': _entityName,
        'data': _entries.map((e) => e.toJson()).toList(),
      });
    } catch (_) {}
  }

  Future<void> _loadHistory({
    bool silent = false,
    bool scrollToBottom = true,
  }) async {
    if (!silent) {
      setState(() {
        _isLoading = _entries.isEmpty && !_hasError;
      });
    }

    try {
      dynamic response;
      switch (widget.entityType) {
        case ChangeHistoryEntityType.building:
          response = await _apiService.getBuildingChangeHistory(widget.entityId);
          break;
        case ChangeHistoryEntityType.room:
          response = await _apiService.getRoomChangeHistory(widget.entityId);
          break;
        case ChangeHistoryEntityType.iotDevice:
          response =
              await _apiService.getIoTDeviceChangeHistory(widget.entityId);
          break;
      }

      if (!mounted) return;

      if (response is Map && response['success'] == true) {
        final rawList = response['data'];
        final parsed = rawList is List
            ? rawList
                .whereType<Map>()
                .map((item) =>
                    ChangeHistoryEntry.fromJson(Map<String, dynamic>.from(item)))
                .toList()
            : <ChangeHistoryEntry>[];

        final sorted = _sortOldestFirst(parsed);
        final serverName = response['entityName']?.toString().trim();

        setState(() {
          _entries = sorted;
          if (serverName != null && serverName.isNotEmpty) {
            _entityName = serverName;
          }
          _hasError = false;
          _errorMessage = '';
        });

        await _saveHistoryCache();
        if (scrollToBottom) {
          _scrollToBottom(animate: silent);
        }
      } else {
        throw Exception(
          (response is Map && response['message'] != null)
              ? response['message'].toString()
              : 'Gagal memuat historis perubahan',
        );
      }
    } catch (e) {
      if (!mounted) return;

      if (!silent) {
        if (Helpers.isNetworkError(e)) {
          if (_entries.isNotEmpty) {
            Helpers.showOfflineCacheNotice(context);
          } else {
            Helpers.showServerError(context);
          }
        } else {
          Helpers.showSnackBar(
            context,
            Helpers.extractBackendMessage(
              e,
              fallback: 'Gagal memuat historis perubahan',
            ),
            isError: true,
          );
        }
      }

      if (_entries.isEmpty) {
        setState(() {
          _hasError = true;
          _errorMessage = Helpers.friendlyErrorMessage(e);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _handleManualRefresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);

    try {
      ServerStatusIndicator.checkNow();
      await _loadHistory(scrollToBottom: true);
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss WIB';
  }

  String _formatDay(DateTime dt) {
    final local = dt.toLocal();
    final index = (local.weekday - 1).clamp(0, 6);
    return _indonesianDays[index];
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = _indonesianMonths[(local.month - 1).clamp(0, 11)];
    return '$day $month ${local.year}';
  }

  IconData _entityIcon() {
    switch (widget.entityType) {
      case ChangeHistoryEntityType.building:
        return Icons.business_outlined;
      case ChangeHistoryEntityType.room:
        return Icons.meeting_room_outlined;
      case ChangeHistoryEntityType.iotDevice:
        return Icons.sensors_outlined;
    }
  }

  String _createdBadgeLabel() {
    switch (widget.entityType) {
      case ChangeHistoryEntityType.building:
        return 'Gedung Dibuat';
      case ChangeHistoryEntityType.room:
        return 'Ruangan Dibuat';
      case ChangeHistoryEntityType.iotDevice:
        return 'Device Dibuat';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historis Perubahan'),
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
      body: SafeArea(
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading && _entries.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_hasError && _entries.isEmpty) {
      return AnimatedOpacity(
        opacity: _isRefreshing ? 0.55 : 1.0,
        duration: const Duration(milliseconds: 150),
        child: _buildErrorState(),
      );
    }

    if (_entries.isEmpty) {
      return _buildEmptyState();
    }

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      itemCount: _entries.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return _buildSummaryBanner();
        }
        final entryIndex = index - 1;
        final entry = _entries[entryIndex];
        final previousEntry =
            entryIndex > 0 ? _entries[entryIndex - 1] : null;
        return _buildHistoryCard(entry, previousEntry, entryIndex);
      },
    );
  }

  Widget _buildSummaryBanner() {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.cardBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(_entityIcon(), color: AppColors.primary, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${widget.entityType.displayLabel} • $_entityName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    fontFamily: 'Inter',
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Total ${_entries.length} catatan historis perubahan',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    fontFamily: 'Inter',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryCard(
    ChangeHistoryEntry entry,
    ChangeHistoryEntry? previousEntry,
    int entryIndex,
  ) {
    final isCreate = entry.isInitialCreate || entryIndex == 0;
    final badgeColor = isCreate ? AppColors.success : AppColors.primary;
    final badgeLabel = isCreate ? _createdBadgeLabel() : 'Perubahan #$entryIndex';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.cardBackground,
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
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: badgeColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isCreate
                            ? Icons.add_circle_outline_rounded
                            : Icons.history_rounded,
                        size: 14,
                        color: badgeColor,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        badgeLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: badgeColor,
                          fontFamily: 'Inter',
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Text(
                  _formatTime(entry.editedAt),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                    fontFamily: 'Inter',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 10),
            _buildDetailRow(
              icon: Icons.access_time_rounded,
              label: 'Waktu',
              value: _formatTime(entry.editedAt),
            ),
            _buildDetailRow(
              icon: Icons.today_outlined,
              label: 'Hari',
              value: _formatDay(entry.editedAt),
            ),
            _buildDetailRow(
              icon: Icons.calendar_today_outlined,
              label: 'Tanggal',
              value: _formatDate(entry.editedAt),
            ),
            const SizedBox(height: 4),
            ..._buildEntitySnapshotRows(entry, previousEntry),
            const SizedBox(height: 4),
            _buildDetailRow(
              icon: Icons.person_outline_rounded,
              label: isCreate ? 'Dibuat oleh' : 'Diedit oleh',
              value: entry.displayEditedBy,
              highlightValue: true,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildEntitySnapshotRows(
    ChangeHistoryEntry entry,
    ChangeHistoryEntry? previousEntry,
  ) {
    switch (widget.entityType) {
      case ChangeHistoryEntityType.building:
        return [
          _buildDetailRow(
            icon: Icons.business_outlined,
            label: 'Nama Gedung',
            value: entry.buildingName,
            isChanged: previousEntry != null &&
                entry.buildingName != previousEntry.buildingName,
          ),
          _buildDetailRow(
            icon: Icons.tag_outlined,
            label: 'Kode Gedung',
            value: entry.buildingCode,
            isChanged: previousEntry != null &&
                entry.buildingCode != previousEntry.buildingCode,
          ),
          _buildDetailRow(
            icon: Icons.description_outlined,
            label: 'Deskripsi Gedung',
            value: entry.buildingDescription,
            isChanged: previousEntry != null &&
                entry.buildingDescription != previousEntry.buildingDescription,
          ),
        ];
      case ChangeHistoryEntityType.room:
        return [
          _buildDetailRow(
            icon: Icons.meeting_room_outlined,
            label: 'Nama Ruangan',
            value: entry.roomName,
            isChanged:
                previousEntry != null && entry.roomName != previousEntry.roomName,
          ),
          _buildDetailRow(
            icon: Icons.business_outlined,
            label: 'Gedung Terkait',
            value: entry.roomBuildingName,
            isChanged: previousEntry != null &&
                entry.roomBuildingName != previousEntry.roomBuildingName,
          ),
          _buildDetailRow(
            icon: Icons.sensors_outlined,
            label: 'Device IoT',
            value: entry.roomIotDeviceName,
            isChanged: previousEntry != null &&
                entry.roomIotDeviceName != previousEntry.roomIotDeviceName,
          ),
          _buildDetailRow(
            icon: Icons.visibility_outlined,
            label: 'Tampilkan di Dashboard',
            value: entry.roomIsVisibleOnDashboard
                ? 'Ditampilkan'
                : 'Disembunyikan',
            isChanged: previousEntry != null &&
                entry.roomIsVisibleOnDashboard !=
                    previousEntry.roomIsVisibleOnDashboard,
          ),
        ];
      case ChangeHistoryEntityType.iotDevice:
        return [
          _buildDetailRow(
            icon: Icons.sensors_outlined,
            label: 'Nama Device IoT',
            value: entry.deviceName,
            isChanged: previousEntry != null &&
                entry.deviceName != previousEntry.deviceName,
          ),
          _buildDetailRow(
            icon: Icons.description_outlined,
            label: 'Deskripsi Device IoT',
            value: entry.deviceDescription,
            isChanged: previousEntry != null &&
                entry.deviceDescription != previousEntry.deviceDescription,
          ),
          _buildDetailRow(
            icon: Icons.link_rounded,
            label: 'Endpoint API',
            value: entry.deviceApiEndpoint,
            isChanged: previousEntry != null &&
                entry.deviceApiEndpoint != previousEntry.deviceApiEndpoint,
          ),
        ];
    }
  }

  Widget _buildDetailRow({
    required IconData icon,
    required String label,
    required String value,
    bool highlightValue = false,
    bool isChanged = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 14, color: AppColors.textHint),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 132,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
                fontFamily: 'Inter',
              ),
            ),
          ),
          const Text(
            ': ',
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary,
              fontFamily: 'Inter',
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: (highlightValue || isChanged)
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: highlightValue
                          ? AppColors.primaryDark
                          : AppColors.textPrimary,
                      height: 1.35,
                      fontFamily: 'Inter',
                    ),
                  ),
                ),
                if (isChanged)
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(top: 5, left: 6),
                    decoration: const BoxDecoration(
                      color: _changedFieldDotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.history_toggle_off_rounded,
              size: 72,
              color: AppColors.textHint,
            ),
            const SizedBox(height: 16),
            Text(
              'Belum ada historis perubahan',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Riwayat perubahan akan muncul otomatis setiap kali data diperbarui.',
              textAlign: TextAlign.center,
              style: TextStyle(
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
              'Tidak dapat memuat historis',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              isNetwork
                  ? 'Tidak dapat terhubung ke server untuk memuat historis perubahan.\nPeriksa koneksi internet Anda atau coba beberapa saat lagi.'
                  : 'Terjadi kesalahan saat memuat historis perubahan.\nSilakan coba lagi.',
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
}