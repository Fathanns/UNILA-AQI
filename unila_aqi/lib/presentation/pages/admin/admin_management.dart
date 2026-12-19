import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/colors.dart';
import '../../../core/services/api_service.dart';
import '../../../data/models/user.dart';

class AdminManagementScreen extends StatefulWidget {
  const AdminManagementScreen({super.key});

  @override
  State<AdminManagementScreen> createState() => _AdminManagementScreenState();
}

class _AdminManagementScreenState extends State<AdminManagementScreen> {
  final ApiService _apiService = ApiService();

  List<User> _users = [];
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _errorMessage;

  static final RegExp _emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final RegExp _passwordComplexityRegex =
      RegExp(r'^(?=.*[a-zA-Z])(?=.*\d)');

  @override
  void initState() {
    super.initState();
    _loadAdminUsers();
  }

  Future<void> _loadAdminUsers({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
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
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = _cleanErrorMessage(e);
      });
    }
  }

  String _cleanErrorMessage(Object error) {
    final msg = error.toString().replaceFirst('Exception: ', '').trim();
    return msg.isEmpty ? 'Terjadi kesalahan saat menghubungi server' : msg;
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : const Color(0xFF28A745),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return 'Belum pernah login';
    final local = dt.toLocal();
    return DateFormat('dd MMM yyyy, HH:mm', 'id_ID').format(local);
  }

  Future<void> _openCreateAdminDialog() async {
    final formKey = GlobalKey<FormState>();
    final usernameController = TextEditingController();
    final emailController = TextEditingController();
    final passwordController = TextEditingController();
    bool obscurePassword = true;
    bool submitting = false;

    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Text(
                'Tambah Akun Admin',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              content: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: usernameController,
                        enabled: !submitting,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Username',
                          prefixIcon: Icon(Icons.person_outline),
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          final v = (value ?? '').trim();
                          if (v.isEmpty) return 'Username wajib diisi';
                          if (v.length < 3) return 'Minimal 3 karakter';
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: emailController,
                        enabled: !submitting,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.email_outlined),
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          final v = (value ?? '').trim().toLowerCase();
                          if (v.isEmpty) return 'Email wajib diisi';
                          if (!_emailRegex.hasMatch(v)) {
                            return 'Format email tidak valid';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: passwordController,
                        enabled: !submitting,
                        obscureText: obscurePassword,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          labelText: 'Password Awal',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: const OutlineInputBorder(),
                          helperText: 'Min. 8 karakter, kombinasi huruf & angka',
                          suffixIcon: IconButton(
                            onPressed: () {
                              setDialogState(() {
                                obscurePassword = !obscurePassword;
                              });
                            },
                            icon: Icon(
                              obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (value) {
                          final v = value ?? '';
                          if (v.isEmpty) return 'Password wajib diisi';
                          if (v.length < 8) return 'Minimal 8 karakter';
                          if (!_passwordComplexityRegex.hasMatch(v)) {
                            return 'Harus mengandung huruf dan angka';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: submitting
                      ? null
                      : () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Batal'),
                ),
                ElevatedButton(
                  onPressed: submitting
                      ? null
                      : () async {
                          if (!(formKey.currentState?.validate() ?? false)) {
                            return;
                          }
                          setDialogState(() => submitting = true);
                          try {
                            await _apiService.createAdminUser({
                              'username': usernameController.text.trim(),
                              'email': emailController.text.trim().toLowerCase(),
                              'password': passwordController.text,
                            });
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop(true);
                            }
                          } catch (e) {
                            setDialogState(() => submitting = false);
                            _showSnackBar(_cleanErrorMessage(e), isError: true);
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Simpan'),
                ),
              ],
            );
          },
        );
      },
    );

    usernameController.dispose();
    emailController.dispose();
    passwordController.dispose();

    if (created == true) {
      _showSnackBar('Akun admin baru berhasil dibuat');
      await _loadAdminUsers(silent: true);
    }
  }

  Future<void> _confirmToggleStatus(User user) async {
    final nextActive = !user.isActive;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          nextActive ? 'Aktifkan Akun' : 'Nonaktifkan Akun',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        content: Text(
          nextActive
              ? 'Aktifkan kembali akun admin "${user.username}"?'
              : 'Nonaktifkan akun admin "${user.username}"? Semua sesi aktif akun ini akan langsung dihentikan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  nextActive ? const Color(0xFF28A745) : Colors.orange[700],
              foregroundColor: Colors.white,
            ),
            child: Text(nextActive ? 'Aktifkan' : 'Nonaktifkan'),
          ),
        ],
      ),
    );

    if (confirmed != true || _isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await _apiService.updateAdminUserStatus(user.id, nextActive);
      _showSnackBar(
        nextActive
            ? 'Akun "${user.username}" berhasil diaktifkan'
            : 'Akun "${user.username}" berhasil dinonaktifkan',
      );
      await _loadAdminUsers(silent: true);
    } catch (e) {
      _showSnackBar(_cleanErrorMessage(e), isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _openResetPasswordDialog(User user) async {
    final formKey = GlobalKey<FormState>();
    final passwordController = TextEditingController();
    bool obscurePassword = true;
    bool submitting = false;

    final updated = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Text(
                'Reset Password "${user.username}"',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              content: Form(
                key: formKey,
                child: TextFormField(
                  controller: passwordController,
                  enabled: !submitting,
                  obscureText: obscurePassword,
                  decoration: InputDecoration(
                    labelText: 'Password Baru',
                    prefixIcon: const Icon(Icons.lock_reset),
                    border: const OutlineInputBorder(),
                    helperText: 'Min. 8 karakter, kombinasi huruf & angka',
                    suffixIcon: IconButton(
                      onPressed: () {
                        setDialogState(
                          () => obscurePassword = !obscurePassword,
                        );
                      },
                      icon: Icon(
                        obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (value) {
                    final v = value ?? '';
                    if (v.isEmpty) return 'Password baru wajib diisi';
                    if (v.length < 8) return 'Minimal 8 karakter';
                    if (!_passwordComplexityRegex.hasMatch(v)) {
                      return 'Harus mengandung huruf dan angka';
                    }
                    return null;
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: submitting
                      ? null
                      : () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Batal'),
                ),
                ElevatedButton(
                  onPressed: submitting
                      ? null
                      : () async {
                          if (!(formKey.currentState?.validate() ?? false)) {
                            return;
                          }
                          setDialogState(() => submitting = true);
                          try {
                            await _apiService.resetAdminUserPassword(
                              user.id,
                              passwordController.text,
                            );
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop(true);
                            }
                          } catch (e) {
                            setDialogState(() => submitting = false);
                            _showSnackBar(_cleanErrorMessage(e), isError: true);
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Reset'),
                ),
              ],
            );
          },
        );
      },
    );

    passwordController.dispose();

    if (updated == true) {
      _showSnackBar('Password akun "${user.username}" berhasil direset');
    }
  }

  Future<void> _confirmForceLogout(User user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Paksa Logout',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Akhiri semua sesi aktif untuk akun "${user.username}" di seluruh perangkat?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange[700],
              foregroundColor: Colors.white,
            ),
            child: const Text('Paksa Logout'),
          ),
        ],
      ),
    );

    if (confirmed != true || _isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await _apiService.forceLogoutAdminUser(user.id);
      _showSnackBar('Sesi aktif akun "${user.username}" telah diakhiri');
    } catch (e) {
      _showSnackBar(_cleanErrorMessage(e), isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _confirmDeleteAdmin(User user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Hapus Akun Admin',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Akun "${user.username}" akan dihapus secara permanen dan langsung ter-logout dari semua perangkat. Lanjutkan?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (confirmed != true || _isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await _apiService.deleteAdminUser(user.id);
      _showSnackBar('Akun admin "${user.username}" berhasil dihapus');
      await _loadAdminUsers(silent: true);
    } catch (e) {
      _showSnackBar(_cleanErrorMessage(e), isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = _users.where((u) => u.isActive).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kelola Admin'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isSubmitting ? null : _openCreateAdminDialog,
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Tambah Admin'),
      ),
      body: SafeArea(
        child: _buildBody(activeCount),
      ),
    );
  }

  Widget _buildBody(int activeCount) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: AppColors.error),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _loadAdminUsers,
                icon: const Icon(Icons.refresh),
                label: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      );
    }

    if (_users.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.manage_accounts, size: 56, color: Colors.grey[400]),
              const SizedBox(height: 12),
              const Text(
                'Belum ada akun admin terdaftar.',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _loadAdminUsers(silent: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                const Icon(Icons.shield_outlined, color: AppColors.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Total ${_users.length} akun ($activeCount aktif)',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ..._users.map(_buildUserCard),
        ],
      ),
    );
  }

  Widget _buildUserCard(User user) {
    final isSuper = user.isSuperAdmin;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isSuper
              ? AppColors.primary.withOpacity(0.4)
              : AppColors.border,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: isSuper
                      ? AppColors.primary
                      : (user.isActive ? Colors.blueGrey[700] : Colors.grey),
                  child: Icon(
                    isSuper ? Icons.verified_user : Icons.admin_panel_settings,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              user.username,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildBadge(
                            label: isSuper ? 'Super Admin' : 'Admin',
                            bgColor: isSuper
                                ? AppColors.primary.withOpacity(0.12)
                                : Colors.blueGrey.withOpacity(0.12),
                            textColor: isSuper
                                ? AppColors.primary
                                : Colors.blueGrey[800]!,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        user.email.isNotEmpty ? user.email : '-',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: Colors.grey[700]),
                      ),
                    ],
                  ),
                ),
                if (isSuper)
                  const Tooltip(
                    message: 'Akun Super Admin dilindungi',
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(Icons.lock_outline,
                          size: 20, color: AppColors.primary),
                    ),
                  )
                else
                  PopupMenuButton<String>(
                    enabled: !_isSubmitting,
                    onSelected: (action) {
                      switch (action) {
                        case 'toggle':
                          _confirmToggleStatus(user);
                          break;
                        case 'reset':
                          _openResetPasswordDialog(user);
                          break;
                        case 'force_logout':
                          _confirmForceLogout(user);
                          break;
                        case 'delete':
                          _confirmDeleteAdmin(user);
                          break;
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'toggle',
                        child: Row(
                          children: [
                            Icon(
                              user.isActive
                                  ? Icons.block
                                  : Icons.check_circle_outline,
                              size: 20,
                              color: user.isActive
                                  ? Colors.orange[800]
                                  : const Color(0xFF28A745),
                            ),
                            const SizedBox(width: 10),
                            Text(user.isActive
                                ? 'Nonaktifkan Akun'
                                : 'Aktifkan Akun'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'reset',
                        child: Row(
                          children: [
                            Icon(Icons.lock_reset, size: 20),
                            SizedBox(width: 10),
                            Text('Reset Password'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'force_logout',
                        child: Row(
                          children: [
                            Icon(Icons.logout, size: 20),
                            SizedBox(width: 10),
                            Text('Paksa Logout'),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete_outline,
                                size: 20, color: AppColors.error),
                            SizedBox(width: 10),
                            Text(
                              'Hapus Akun',
                              style: TextStyle(color: AppColors.error),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 10),
            const Divider(height: 1),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _buildBadge(
                  label: user.isActive ? 'Aktif' : 'Nonaktif',
                  bgColor: user.isActive
                      ? const Color(0xFF28A745).withOpacity(0.12)
                      : AppColors.error.withOpacity(0.12),
                  textColor: user.isActive
                      ? const Color(0xFF1E7E34)
                      : AppColors.error,
                ),
                Text(
                  'Dibuat: ${_formatDateTime(user.createdAt)}',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
                Text(
                  'Login terakhir: ${_formatDateTime(user.lastLogin)}',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBadge({
    required String label,
    required Color bgColor,
    required Color textColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
      ),
    );
  }
}
