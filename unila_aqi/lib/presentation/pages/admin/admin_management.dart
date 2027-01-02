import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/server_status_service.dart';
import '../../../core/services/socket_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/utils/helpers.dart';
import '../../../core/utils/concurrency_conflict.dart';
import '../../../core/utils/validators.dart';
import '../../../data/models/user.dart';
import '../../widgets/common/server_status_indicator.dart';

class AdminManagementScreen extends StatefulWidget {
  const AdminManagementScreen({super.key});

  @override
  State<AdminManagementScreen> createState() => _AdminManagementScreenState();
}

class _AdminManagementScreenState extends State<AdminManagementScreen> {
  final ApiService _apiService = ApiService();
  final SocketService _socketService = SocketService();
  final StorageService _storage = StorageService();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ServerStatusService _serverStatusService = ServerStatusService();

  static const String _cacheKey = 'cache_admin_users';
  static const Duration _reloadDebounce = Duration(milliseconds: 600);

  bool _wasOffline = false;
  bool _wasDisconnected = false;
  List<User> _users = [];
  List<User> _filteredUsers = [];
  bool _isLoading = false;
  bool _isRefreshing = false;
  bool _isSubmitting = false;
  bool _hasError = false;
  String _errorMessage = '';

  Timer? _reloadTimer;
  StreamSubscription<Map<String, dynamic>>? _dataSubscription;
  StreamSubscription<bool>? _connectionSubscription;

  @override
  void initState() {
    super.initState();
    _wasOffline =
        !(_serverStatusService.status.value ?? _socketService.isConnected);
    _serverStatusService.status.addListener(_onServerStatusChanged);
    _loadCacheThenFetch();
    _subscribeRealtime();
  }

  @override
  void dispose() {
    _reloadTimer?.cancel();
    _dataSubscription?.cancel();
    _connectionSubscription?.cancel();
    _serverStatusService.status.removeListener(_onServerStatusChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _subscribeRealtime() {
    if (!_socketService.isConnected && !_socketService.isConnecting) {
      _socketService.connect();
    }

    _dataSubscription = _socketService.dataStream.listen(_onRealtimeEvent);

    _connectionSubscription =
        _socketService.connectionStream.listen((connected) {
      if (!mounted) return;
      if (!connected) {
        _wasDisconnected = true;
        return;
      }
      if (_wasDisconnected) {
        _wasDisconnected = false;
        _scheduleReload();
      }
    });
  }

  void _onRealtimeEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    if (event['type'] != 'admin-users-updated') return;

    final raw = event['data'];
    if (raw is Map) {
      final data = Map<String, dynamic>.from(raw);
      final action = data['action']?.toString();
      final userId = data['userId']?.toString();
      if (action == 'deleted' && userId != null && userId.isNotEmpty) {
        _users.removeWhere((u) => u.id == userId);
        _filterUsers(_searchController.text);
        _storage.setJson(_cacheKey, {
          'data': _users.map((u) => u.toJson()).toList(),
        }).catchError((_) {});
      }
    }
    _scheduleReload();
  }

  void _scheduleReload() {
    _reloadTimer?.cancel();
    _reloadTimer = Timer(_reloadDebounce, () {
      if (mounted) _loadAdminUsers(silent: true);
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

    if (_wasOffline || (_hasError && _users.isEmpty)) {
      _wasOffline = false;
      _handleAutoRecover();
    }
  }

  Future<void> _handleAutoRecover() async {
    if (!mounted || _isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      await _loadAdminUsers(silent: true);
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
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
            .map((e) => User.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        if (mounted) {
          setState(() {
            _users = list;
          });
          _filterUsers(_searchController.text);
        }
      } catch (_) {
        // Cache rusak — abaikan
      }
    }

    await _loadAdminUsers();
  }

  Future<void> _loadAdminUsers({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _isLoading = _users.isEmpty && !_hasError;
      });
    }

    try {
      final response = await _apiService.getAdminUsers();
      final rawList = response['users'] as List<dynamic>? ?? [];
      final parsed = rawList
          .whereType<Map>()
          .map((item) => User.fromJson(Map<String, dynamic>.from(item)))
          .toList();

      if (!mounted) return;
      setState(() {
        _users = parsed;
        _hasError = false;
        _errorMessage = '';
      });
      _filterUsers(_searchController.text);

      try {
        await _storage.setJson(_cacheKey, {
          'data': parsed.map((u) => u.toJson()).toList(),
        });
      } catch (_) {}
    } catch (e) {
      if (!mounted) return;

      if (Helpers.isNetworkError(e)) {
        if (_users.isNotEmpty) {
          Helpers.showOfflineCacheNotice(context);
        } else {
          Helpers.showServerError(context);
        }
      } else {
        final msg = Helpers.extractBackendMessage(
          e,
          fallback: 'Gagal memuat daftar akun admin',
        );
        Helpers.showSnackBar(context, msg, isError: true);
      }

      if (_users.isEmpty) {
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
      await _loadAdminUsers(silent: true);
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  void _filterUsers(String query) {
    List<User> filtered = _users;

    if (query.trim().isNotEmpty) {
      final search = query.trim().toLowerCase();
      filtered = filtered.where((user) {
        final name = user.name.toLowerCase();
        final adminId = user.adminId.toLowerCase();
        final username = user.username.toLowerCase();
        final email = user.email.toLowerCase();
        return name.contains(search) ||
            adminId.contains(search) ||
            username.contains(search) ||
            email.contains(search);
      }).toList();
    }

    filtered = List<User>.from(filtered)
      ..sort((a, b) {
        if (a.isSuperAdmin && !b.isSuperAdmin) return -1;
        if (b.isSuperAdmin && !a.isSuperAdmin) return 1;
        return b.createdAt.compareTo(a.createdAt);
      });

    if (mounted) {
      setState(() => _filteredUsers = filtered);
    } else {
      _filteredUsers = filtered;
    }
  }

  void _navigateToAddAdmin() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AddEditAdminScreen(
          onAdminSaved: () => _loadAdminUsers(silent: true),
        ),
      ),
    );
  }

  void _navigateToEditAdmin(User user) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AddEditAdminScreen(
          user: user,
          onAdminSaved: () => _loadAdminUsers(silent: true),
        ),
      ),
    );
  }

  Future<void> _confirmToggleStatus(User user) async {
    final nextActive = !user.isActive;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: Text(
          nextActive ? 'Aktifkan Akun' : 'Nonaktifkan Akun',
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            fontFamily: 'Inter',
          ),
        ),
        content: Text(
          nextActive
              ? 'Aktifkan kembali akun admin "${user.username}"?'
              : 'Nonaktifkan akun admin "${user.username}"? Semua sesi aktif akun ini akan langsung dihentikan.',
          textAlign: TextAlign.justify,
          style: const TextStyle(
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
                    backgroundColor:
                        nextActive ? AppColors.success : AppColors.error,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    nextActive ? 'Aktifkan' : 'Nonaktifkan',
                    style: const TextStyle(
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

    if (confirmed != true || _isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await _apiService.updateAdminUserStatus(user.id, nextActive);
      if (mounted) {
        Helpers.showSnackBar(
          context,
          nextActive
              ? 'Akun "${user.username}" berhasil diaktifkan'
              : 'Akun "${user.username}" berhasil dinonaktifkan',
        );
      }
      await _loadAdminUsers(silent: true);
    } catch (e) {
      if (!mounted) return;
      if (Helpers.isNetworkError(e)) {
        Helpers.showServerError(context);
      } else {
        final msg = Helpers.extractBackendMessage(
          e,
          fallback: 'Gagal memperbarui status akun',
        );
        Helpers.showSnackBar(context, msg, isError: true);
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _confirmDeleteAdmin(User user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Text(
          'Hapus Akun Admin',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            fontFamily: 'Inter',
          ),
        ),
        content: Text(
          'Akun "${user.username}" akan dihapus secara permanen dan langsung ter-logout dari semua perangkat. Lanjutkan?',
          textAlign: TextAlign.justify,
          style: const TextStyle(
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

    if (confirmed != true || _isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await _apiService.deleteAdminUser(user.id);
      if (mounted) {
        Helpers.showSnackBar(
          context,
          'Akun admin "${user.username}" berhasil dihapus',
        );
      }
      await _loadAdminUsers(silent: true);
    } catch (e) {
      if (!mounted) return;
      if (Helpers.isNetworkError(e)) {
        Helpers.showServerError(context);
      } else {
        final msg = Helpers.extractBackendMessage(
          e,
          fallback: 'Gagal menghapus akun admin',
        );
        Helpers.showSnackBar(context, msg, isError: true);
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  // ============================================================
  // WIDGETS — selaras dengan Kelola Gedung, Ruangan & Device IoT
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
                color: Colors.white.withOpacity(0.5),
                width: 3,
              ),
            ),
            child: const Icon(
              Icons.manage_accounts,
              size: 44,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Kelola Admin',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              fontFamily: 'Inter',
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.25),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '${_users.length} AKUN TERDAFTAR',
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
              onPressed: _isSubmitting ? null : _navigateToAddAdmin,
              icon: const Icon(Icons.add, size: 18, color: Colors.white),
              label: const Text(
                'TAMBAH AKUN',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'Inter',
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white, width: 1.5),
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

  Widget _buildSummarySection() {
    final activeCount = _users.where((u) => u.isActive).length;
    final inactiveCount = _users.length - activeCount;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: _buildStatCard(
              icon: Icons.check_circle_outline,
              label: 'Aktif',
              value: '$activeCount',
              color: AppColors.success,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildStatCard(
              icon: Icons.block_outlined,
              label: 'Nonaktif',
              value: '$inactiveCount',
              color: AppColors.error,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: color,
                fontFamily: 'Inter',
              ),
            ),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
                fontFamily: 'Inter',
              ),
            ),
          ],
        ),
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
      child: TextField(
        controller: _searchController,
        focusNode: _searchFocusNode,
        onTapOutside: (_) => _searchFocusNode.unfocus(),
        decoration: InputDecoration(
          hintText: 'Cari admin...',
          prefixIcon: const Icon(
            Icons.search,
            size: 20,
            color: AppColors.textHint,
          ),
          filled: true,
          fillColor: AppColors.surface,
          hoverColor: Colors.transparent,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
          suffixIcon: _searchController.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () {
                    _searchController.clear();
                    _filterUsers('');
                  },
                )
              : null,
        ),
        onChanged: _filterUsers,
      ),
    );
  }

  Widget _buildAdminCard(User user) {
    final isSuper = user.isSuperAdmin;
    final statusColor = user.isActive ? AppColors.success : AppColors.error;
    final iconBgColor = isSuper
        ? AppColors.primary.withOpacity(0.1)
        : (user.isActive
            ? AppColors.primary.withOpacity(0.1)
            : AppColors.error.withOpacity(0.1));
    final iconColor = isSuper
        ? AppColors.primary
        : (user.isActive ? AppColors.primary : AppColors.error);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: iconBgColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    isSuper ? Icons.verified_user : Icons.admin_panel_settings,
                    size: 24,
                    color: iconColor,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        user.displayName,
                        softWrap: true,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                          fontFamily: 'Inter',
                          height: 1.25,
                        ),
                      ),
                      if (!isSuper) ...[
                        const SizedBox(height: 2),
                        Text(
                          user.adminId.isNotEmpty ? user.adminId : '-',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textHint,
                            fontFamily: 'Inter',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isSuper
                        ? AppColors.primary.withOpacity(0.1)
                        : AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    isSuper ? 'Super Admin' : 'Administrator',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isSuper
                          ? AppColors.primary
                          : AppColors.textSecondary,
                      fontFamily: 'Inter',
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        user.isActive ? Icons.check_circle : Icons.cancel,
                        size: 12,
                        color: statusColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        user.isActive ? 'Aktif' : 'Nonaktif',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                          fontFamily: 'Inter',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.calendar_today,
                  size: 12,
                  color: AppColors.textHint,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Dibuat: ${Helpers.formatDateTime(user.createdAt.toLocal())}',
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
                const Icon(
                  Icons.login,
                  size: 12,
                  color: AppColors.textHint,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Login terakhir: ${user.lastLogin != null ? Helpers.formatDateTime(user.lastLogin!.toLocal()) : 'Belum pernah login'}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textHint,
                      fontFamily: 'Inter',
                    ),
                  ),
                ),
              ],
            ),
            if (!isSuper) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Aktifkan Akun',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ),
                  Switch(
                    value: user.isActive,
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
                    onChanged: _isSubmitting
                        ? null
                        : (_) => _confirmToggleStatus(user),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            const Divider(height: 1),
            if (isSuper)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    Icon(
                      Icons.lock_outline,
                      size: 15,
                      color: AppColors.primary,
                    ),
                    SizedBox(width: 6),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildCardAction(
                        icon: Icons.edit_outlined,
                        label: 'Edit',
                        color: AppColors.primary,
                        onTap: _isSubmitting
                            ? null
                            : () => _navigateToEditAdmin(user),
                      ),
                    ),
                    Container(width: 1, height: 24, color: AppColors.border),
                    Expanded(
                      child: _buildCardAction(
                        icon: Icons.delete_outline,
                        label: 'Hapus',
                        color: AppColors.error,
                        onTap: _isSubmitting
                            ? null
                            : () => _confirmDeleteAdmin(user),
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

  Widget _buildCardAction({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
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

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.manage_accounts_outlined,
              size: 72,
              color: AppColors.textHint,
            ),
            const SizedBox(height: 16),
            Text(
              hasSearch ? 'Admin tidak ditemukan' : 'Belum ada akun admin',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              hasSearch
                  ? 'Tidak ada akun admin yang cocok dengan kata kunci "${_searchController.text.trim()}".'
                  : 'Tambahkan akun admin baru melalui tombol di atas.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
                height: 1.5,
                fontFamily: 'Inter',
              ),
            ),
            if (hasSearch) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () {
                  _searchController.clear();
                  _filterUsers('');
                },
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Reset Pencarian'),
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
        title: const Text('Kelola Admin'),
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
          _buildSummarySection(),
          _buildSearchCard(),
          if (_isLoading && _users.isEmpty)
            const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_hasError && _users.isEmpty)
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.6,
              child: AnimatedOpacity(
                opacity: _isRefreshing ? 0.55 : 1.0,
                duration: const Duration(milliseconds: 150),
                child: _buildErrorState(),
              ),
            )
          else if (_filteredUsers.isEmpty)
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.5,
              child: _buildEmptyState(),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(
                children: _filteredUsers.map(_buildAdminCard).toList(),
              ),
            ),
        ],
      ),
    );
  }
}

// ============================================================
// ADD / EDIT ADMIN SCREEN — selaras dengan Tambah / Edit Gedung
// ============================================================
class AddEditAdminScreen extends StatefulWidget {
  final User? user;
  final VoidCallback onAdminSaved;

  const AddEditAdminScreen({
    super.key,
    this.user,
    required this.onAdminSaved,
  });

  bool get isEditing => user != null;

  @override
  State<AddEditAdminScreen> createState() => _AddEditAdminScreenState();
}

class _AddEditAdminScreenState extends State<AddEditAdminScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _adminIdController = TextEditingController();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final ApiService _apiService = ApiService();

  User? _currentUser;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.isEditing) {
      _currentUser = widget.user;
      final user = _currentUser!;
      _nameController.text = user.name;
      _adminIdController.text = user.adminId;
      _usernameController.text = user.username;
      _emailController.text = user.email;
      _nameController.addListener(_onFormChanged);
      _adminIdController.addListener(_onFormChanged);
      _usernameController.addListener(_onFormChanged);
      _emailController.addListener(_onFormChanged);
      _passwordController.addListener(_onFormChanged);
      _confirmPasswordController.addListener(_onFormChanged);
    }
  }

  void _applyLatestUser(User latest) {
    setState(() {
      _currentUser = latest;
      _nameController.text = latest.name;
      _adminIdController.text = latest.adminId;
      _usernameController.text = latest.username;
      _emailController.text = latest.email;
      _passwordController.clear();
      _confirmPasswordController.clear();
    });
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  bool get _hasChanges {
    if (!widget.isEditing) return true;
    final user = _currentUser ?? widget.user!;
    final nameChanged = _nameController.text.trim() != user.name.trim();
    final adminIdChanged = _adminIdController.text != user.adminId;
    final usernameChanged = _usernameController.text != user.username;
    final emailChanged = _emailController.text.trim().toLowerCase() !=
        user.email.trim().toLowerCase();
    final passwordFilled = _passwordController.text.isNotEmpty ||
        _confirmPasswordController.text.isNotEmpty;
    return nameChanged ||
        adminIdChanged ||
        usernameChanged ||
        emailChanged ||
        passwordFilled;
  }

  @override
  void dispose() {
    if (widget.isEditing) {
      _nameController.removeListener(_onFormChanged);
      _adminIdController.removeListener(_onFormChanged);
      _usernameController.removeListener(_onFormChanged);
      _emailController.removeListener(_onFormChanged);
      _passwordController.removeListener(_onFormChanged);
      _confirmPasswordController.removeListener(_onFormChanged);
    }
    _nameController.dispose();
    _adminIdController.dispose();
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleEditConflict(
    ConcurrentEditConflictException conflict,
  ) async {
    if (!mounted) return;
    final action = await showConcurrentEditConflictDialog(
      context,
      entityLabel: 'akun admin',
      conflict: conflict,
    );
    if (!mounted) return;

    if (action == ConflictDialogAction.reload) {
      try {
        User? latest;
        if (conflict.latestData != null) {
          latest = User.fromJson(conflict.latestData!);
        } else {
          final currentId = (_currentUser ?? widget.user!).id;
          final res = await _apiService.getAdminUsers();
          if (res is Map && res['users'] is List) {
            for (final raw in (res['users'] as List)) {
              if (raw is Map) {
                final u = User.fromJson(Map<String, dynamic>.from(raw));
                if (u.id == currentId) {
                  latest = u;
                  break;
                }
              }
            }
          }
        }
        if (!mounted) return;
        if (latest != null) {
          _applyLatestUser(latest);
          widget.onAdminSaved();
          Helpers.showSnackBar(
            context,
            'Data akun admin terbaru berhasil dimuat ulang',
          );
        } else {
          widget.onAdminSaved();
          Helpers.showSnackBar(
            context,
            'Akun admin sudah tidak tersedia',
            isError: true,
          );
          Navigator.pop(context);
        }
      } catch (reloadErr) {
        if (!mounted) return;
        Helpers.showSnackBar(
          context,
          Helpers.extractBackendMessage(
            reloadErr,
            fallback: 'Gagal memuat ulang data akun admin terbaru.',
          ),
          isError: true,
        );
      }
    } else if (action == ConflictDialogAction.close) {
      widget.onAdminSaved();
      if (mounted) Navigator.pop(context);
    }
  }

  Future<void> _saveAdmin() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      if (widget.isEditing) {
        final user = _currentUser ?? widget.user!;
        final nameChanged = _nameController.text.trim() != user.name.trim();
        final usernameChanged = _usernameController.text != user.username;
        final emailChanged = _emailController.text.trim().toLowerCase() !=
            user.email.trim().toLowerCase();
        final passwordChanged = _passwordController.text.isNotEmpty;
        final sessionRevoked =
            nameChanged || usernameChanged || emailChanged || passwordChanged;

        final payload = <String, dynamic>{
          'name': _nameController.text.trim(),
          'adminId': _adminIdController.text,
          'username': _usernameController.text,
          'email': _emailController.text.trim().toLowerCase(),
          'expectedOriginal': {
            'name': user.name.trim(),
            'adminId': user.adminId.trim(),
            'username': user.username,
            'email': user.email.trim().toLowerCase(),
            'role': user.role,
            'isActive': user.isActive,
          },
        };
        if (passwordChanged) {
          payload['password'] = _passwordController.text;
        }
        final response = await _apiService.updateAdminUser(user.id, payload);
        final noChanges = response is Map && response['noChanges'] == true;
        final backendSessionRevoked = response is Map &&
                response['sessionRevoked'] is bool
            ? response['sessionRevoked'] as bool
            : sessionRevoked;
        if (mounted) {
          Helpers.showSnackBar(
            context,
            noChanges
                ? 'Data akun admin sudah sesuai dengan versi terbaru'
                : (backendSessionRevoked
                    ? 'Akun admin berhasil diperbarui dan sesi akun terkait telah di-logout'
                    : 'Akun admin telah berhasil diperbarui'),
          );
        }
      } else {
        await _apiService.createAdminUser({
          'name': _nameController.text.trim(),
          'adminId': _adminIdController.text,
          'username': _usernameController.text,
          'email': _emailController.text.trim().toLowerCase(),
          'password': _passwordController.text,
        });
        if (mounted) {
          Helpers.showSnackBar(context, 'Akun admin baru berhasil ditambahkan');
        }
      }

      widget.onAdminSaved();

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
          fallback: widget.isEditing
              ? 'Gagal memperbarui akun admin. Silakan coba lagi.'
              : 'Gagal membuat akun admin. Silakan coba lagi.',
        );
        Helpers.showSnackBar(context, msg, isError: true);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.isEditing;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? 'Edit Akun Admin' : 'Tambah Akun Admin'),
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
              const Text(
                'Nama*',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  fontFamily: 'Inter',
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _nameController,
                enabled: !_isLoading,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  hintText: 'Contoh: Budi Santoso',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final v = (value ?? '').trim();
                  if (v.isEmpty) {
                    return 'Nama wajib diisi';
                  }
                  if (v.length < 2) {
                    return 'Nama minimal 2 karakter';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              const Text(
                'ID Akun*',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  fontFamily: 'Inter',
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _adminIdController,
                enabled: !_isLoading,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  hintText: '3 karakter tanpa spasi',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final v = value ?? '';
                  if (v.isEmpty) {
                    return 'ID akun wajib diisi';
                  }
                  if (RegExp(r'\s').hasMatch(v)) {
                    return 'ID akun tidak boleh mengandung spasi';
                  }
                  if (v.length < 3) {
                    return 'ID akun minimal 3 karakter';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              const Text(
                'Username*',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  fontFamily: 'Inter',
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _usernameController,
                enabled: !_isLoading,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  hintText: 'Contoh: admin_lab (min. 3 karakter, tanpa spasi)',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final v = value ?? '';
                  if (v.isEmpty) {
                    return 'Username wajib diisi';
                  }
                  if (RegExp(r'\s').hasMatch(v)) {
                    return 'Username tidak boleh mengandung spasi';
                  }
                  if (v.length < 3) {
                    return 'Username minimal 3 karakter';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              const Text(
                'Email*',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  fontFamily: 'Inter',
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _emailController,
                enabled: !_isLoading,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  hintText: 'Contoh: admin@unila.ac.id',
                  border: OutlineInputBorder(),
                ),
                validator: (value) => Validators.validateEmail(value?.trim()),
              ),
              const SizedBox(height: 16),
              Text(
                isEditing ? 'Password Baru' : 'Password Awal*',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  fontFamily: 'Inter',
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _passwordController,
                enabled: !_isLoading,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  hintText: isEditing
                      ? 'Kosongkan jika tidak ingin mengubah password'
                      : 'Minimal 8 karakter, huruf dan angka',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    onPressed: () {
                      setState(() => _obscurePassword = !_obscurePassword);
                    },
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                validator: (value) {
                  if (isEditing && (value == null || value.isEmpty)) {
                    return null;
                  }
                  return Validators.validatePassword(value);
                },
              ),
              const SizedBox(height: 16),
              Text(
                isEditing
                    ? 'Konfirmasi Password Baru'
                    : 'Konfirmasi Password Awal*',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  fontFamily: 'Inter',
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _confirmPasswordController,
                enabled: !_isLoading,
                obscureText: _obscureConfirmPassword,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: isEditing
                      ? 'Ulangi password baru jika mengubah password'
                      : 'Ulangi password awal',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    onPressed: () {
                      setState(
                        () => _obscureConfirmPassword = !_obscureConfirmPassword,
                      );
                    },
                    icon: Icon(
                      _obscureConfirmPassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                validator: (value) {
                  final newPass = _passwordController.text;
                  if (isEditing &&
                      newPass.isEmpty &&
                      (value == null || value.isEmpty)) {
                    return null;
                  }
                  return Validators.validateConfirmPassword(value, newPass);
                },
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEditing ? 'Ketentuan Edit Akun:' : 'Ketentuan Akun Admin:',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                        fontFamily: 'Inter',
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isEditing
                          ? '• ID akun minimal 3 karakter tanpa spasi dan belum digunakan\n'
                              '• Username minimal 3 karakter tanpa spasi dan belum digunakan\n'
                              '• Email valid dan belum terdaftar di akun lain\n'
                              '• Password opsional. Jika diisi minimal 8 karakter, kombinasi huruf dan angka\n'
                              '• Menyimpan perubahan selain ID akun akan otomatis me-logout akun terkait dari semua perangkat'
                          : '• ID akun minimal 3 karakter tanpa spasi dan belum digunakan\n'
                              '• Username minimal 3 karakter tanpa spasi dan belum digunakan\n'
                              '• Email valid dan belum terdaftar di akun lain\n'
                              '• Password minimal 8 karakter, kombinasi huruf dan angka',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                        height: 1.5,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: (_isLoading || !_hasChanges) ? null : _saveAdmin,
                  style: ElevatedButton.styleFrom(
                    disabledBackgroundColor: Colors.grey.shade300,
                    disabledForegroundColor: Colors.grey.shade600,
                  ),
                  child: Text(
                    isEditing ? 'SIMPAN PERUBAHAN' : 'SIMPAN AKUN',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      fontFamily: 'Inter',
                    ),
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