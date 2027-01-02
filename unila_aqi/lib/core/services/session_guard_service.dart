import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../presentation/pages/auth/admin_login_screen.dart';
import '../../presentation/pages/auth/mode_selection_screen.dart';
import '../../presentation/providers/auth_provider.dart';
import '../../presentation/providers/room_provider.dart';
import '../constants/colors.dart';
import 'api_service.dart';
import 'socket_service.dart';
import 'storage_service.dart';

/// Mendengarkan event pencabutan sesi (ganti/reset password) secara real-time
/// lewat Socket.IO, memverifikasi sesi saat koneksi pulih (jika sebelumnya
/// offline), dan menangani fallback HTTP 401 agar pop-up tetap muncul di
/// perangkat lain yang masih login.
class SessionGuardService with WidgetsBindingObserver {
  static final SessionGuardService _instance = SessionGuardService._internal();
  factory SessionGuardService() => _instance;
  SessionGuardService._internal();

  /// NavigatorKey global yang dipasang di MaterialApp (main.dart)
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  /// Flag sementara saat perangkat INI sedang menjalankan changePassword,
  /// agar pop-up tidak muncul di perangkat yang mengganti password itu sendiri.
  static bool isChangingPassword = false;

  /// Flag sementara saat perangkat INI sedang menjalankan logout,
  /// agar pop-up "logout dari perangkat lain" tidak muncul di perangkat sendiri.
  static bool isLoggingOut = false;

  StreamSubscription<Map<String, dynamic>>? _socketSub;
  StreamSubscription<bool>? _connectionSub;
  bool _isDialogOpen = false;
  bool _observerAttached = false;
  DateTime? _lastSessionVerifyAt;

  /// Dialog konfirmasi logout bersama (dipakai di Profil Admin & Drawer)
  /// dengan gaya dialog standar aplikasi, tanpa ikon,
  /// tombol Batal ber-outline, dan tombol Logout berwarna merah.
  static Future<bool> showLogoutConfirmationDialog(
    BuildContext context, {
    String message = 'Apakah Anda yakin ingin keluar dari akun ini?',
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text(
            'Logout',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              fontFamily: 'Inter',
            ),
          ),
          content: Text(
            message,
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
                      'Logout',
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
        );
      },
    );

    return confirmed == true;
  }

  void startListening() {
    if (_socketSub == null) {
      _socketSub = SocketService().dataStream.listen((event) {
        if (event['type'] == 'admin-password-changed') {
          final rawData = event['data'];
          if (rawData is Map) {
            _handlePasswordChangedEvent(Map<String, dynamic>.from(rawData));
          }
        }
      });
    }

    // Jika perangkat sempat offline/background saat password diganti,
    // verifikasi ulang sesi secara diam-diam saat Socket.IO tersambung kembali.
    if (_connectionSub == null) {
      _connectionSub = SocketService().connectionStream.listen((connected) {
        if (connected) {
          _verifyActiveSessionOnReconnect();
        }
      });
    }

    if (!_observerAttached) {
      WidgetsBinding.instance.addObserver(this);
      _observerAttached = true;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _verifyActiveSessionOnReconnect();
    }
  }

  Future<void> _verifyActiveSessionOnReconnect() async {
    if (isChangingPassword || isLoggingOut || _isDialogOpen) return;

    final now = DateTime.now();
    if (_lastSessionVerifyAt != null &&
        now.difference(_lastSessionVerifyAt!) < const Duration(seconds: 5)) {
      return;
    }

    final storage = StorageService();
    final token = await storage.getAuthToken();
    if (token == null || token.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final isLoggedIn = prefs.getBool('is_logged_in') ?? false;
    if (!isLoggedIn) return;

    _lastSessionVerifyAt = now;
    try {
      // Jika token sudah dicabut saat perangkat offline, ApiService akan
      // menerima HTTP 401 dan memanggil handleUnauthorizedResponse().
      await ApiService().getUserProfile();
    } catch (_) {
      // Error jaringan / server offline diabaikan; 401 sudah ditangani ApiService.
    }
  }

  /// Fallback untuk respons HTTP 401 dari ApiService atau repository ketika
  /// perangkat melewatkan event Socket.IO (mis. sedang offline/background).
  Future<void> handleUnauthorizedResponse({String? message}) async {
    if (_isDialogOpen) return;

    final normalized = (message ?? '').toLowerCase();
    // Jangan anggap salah password lama / salah login sebagai sesi dicabut
    if (normalized.contains('old password') ||
        normalized.contains('invalid credentials') ||
        normalized.contains('invalid role')) {
      return;
    }

    final isExplicitSessionRevoked = normalized.contains('session expired') ||
        normalized.contains('token') ||
        normalized.contains('inactive') ||
        normalized.contains('disabled');

    if ((isChangingPassword || isLoggingOut) && !isExplicitSessionRevoked) return;

    final storage = StorageService();
    final token = await storage.getAuthToken();
    final prefs = await SharedPreferences.getInstance();
    final isLoggedIn = prefs.getBool('is_logged_in') ?? false;

    // Hanya berlaku untuk admin yang sedang login (abaikan mode publik)
    if (!isLoggedIn || token == null || token.isEmpty) return;

    await _clearLocalSession();
    _showSessionDialog(
      title: 'Sesi Berakhir',
      message:
          'Sesi admin Anda di perangkat ini sudah tidak berlaku. Silakan login kembali.',
    );
  }

  Future<void> _handlePasswordChangedEvent(Map<String, dynamic> data) async {
    if (_isDialogOpen) return;

    final reason = data['reason']?.toString() ?? 'change-password';
    const selfInitiatedReasons = {'change-password', 'profile-updated'};

    // Beri jeda singkat hanya untuk aksi yang berasal dari akun sendiri
    // agar perangkat pengubah sempat menyimpan token baru / menyelesaikan logout.
    if (selfInitiatedReasons.contains(reason) || reason == 'logout') {
      await Future.delayed(const Duration(milliseconds: 600));
    }

    if (_isDialogOpen) return;
    if (isLoggingOut && reason == 'logout') return;
    if (isChangingPassword && selfInitiatedReasons.contains(reason)) return;

    final storage = StorageService();
    final token = await storage.getAuthToken();
    if (token == null || token.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final isLoggedIn = prefs.getBool('is_logged_in') ?? false;
    if (!isLoggedIn) return;

    // Decode payload JWT lokal untuk membandingkan userId & tokenVersion
    final payload = _decodeJwtPayload(token);
    if (payload == null) return;

    final incomingUserId = data['userId']?.toString();
    final localUserId = payload['id']?.toString();
    if (incomingUserId != null &&
        localUserId != null &&
        incomingUserId != localUserId) {
      return;
    }

    final incomingVersion = _toInt(data['tokenVersion']);
    final localVersion = _toInt(payload['tokenVersion']) ?? 0;

    // Jika perangkat ini sudah memegang token versi terbaru, abaikan.
    if (incomingVersion != null && localVersion >= incomingVersion) {
      return;
    }

    // Perangkat lain dengan sesi lama -> hapus kredensial lokal & tampilkan pop-up
    await _clearLocalSession();

    late final String title;
    late final String message;

    switch (reason) {
      case 'logout':
        title = 'Akun Telah Logout';
        message =
            'Akun admin Anda telah logout dari perangkat lain. Demi keamanan, sesi Anda di perangkat ini telah berakhir. Silakan login kembali.';
        break;
      case 'force-logout':
        title = 'Sesi Diakhiri';
        message =
            'Sesi admin Anda telah diakhiri. Silakan login kembali untuk melanjutkan.';
        break;
      case 'account-disabled':
        title = 'Akun Dinonaktifkan';
        message =
            'Akun admin Anda telah dinonaktifkan. Hubungi pihak pengelola jika Anda membutuhkan akses kembali.';
        break;
      case 'account-deleted':
        title = 'Akun Dihapus';
        message =
            'Akun admin Anda telah dihapus. Sesi Anda di perangkat ini telah berakhir.';
        break;
      case 'admin-updated':
        title = 'Informasi Akun Telah Berganti';
        message =
            'Informasi akun admin Anda telah diperbarui. Demi keamanan, sesi Anda di perangkat ini telah berakhir. Silakan login kembali.';
        break;
      case 'profile-updated':
        title = 'Informasi Akun Telah Berganti';
        message =
            'Informasi akun admin Anda telah diperbarui dari perangkat lain. Demi keamanan, sesi Anda di perangkat ini telah berakhir. Silakan login kembali.';
        break;
      case 'admin-reset-password':
      case 'reset-password':
        title = 'Password Telah Berganti';
        message =
            'Password akun admin telah direset. Demi keamanan, sesi Anda di perangkat ini telah berakhir. Silakan login kembali menggunakan password baru.';
        break;
      default:
        title = 'Password Telah Berganti';
        message =
            'Password akun admin telah diganti. Demi keamanan, sesi Anda di perangkat ini telah berakhir. Silakan login kembali menggunakan password baru.';
    }

    _showSessionDialog(
      title: title,
      message: message,
    );
  }

  Future<void> _clearLocalSession() async {
    final storage = StorageService();
    await storage.deleteAuthToken();
    await storage.clearAdminSessionCaches();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user_id');
    await prefs.remove('name');
    await prefs.remove('username');
    await prefs.remove('role');
    await prefs.setBool('is_logged_in', false);
    unawaited(SocketService().reconnectWithCurrentAuth());

    // Sinkronkan state AuthProvider & kosongkan data ruangan di memori
    final context = navigatorKey.currentContext;
    if (context != null) {
      try {
        Provider.of<AuthProvider>(context, listen: false)
            .clearLocalSessionState();
      } catch (_) {}
      try {
        Provider.of<RoomProvider>(context, listen: false).clearSessionRooms();
      } catch (_) {}
    }
  }

  void _resetToAdminDashboardBeforeDialog() {
    FocusManager.instance.primaryFocus?.unfocus();
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;

    var firstRouteIsAdminDashboard = false;
    navigator.popUntil((route) {
      if (route.isFirst) {
        firstRouteIsAdminDashboard =
            route.settings.name == '/admin-dashboard';
        return true;
      }
      return false;
    });

    if (!firstRouteIsAdminDashboard) {
      navigator.pushNamedAndRemoveUntil(
        '/admin-dashboard',
        (route) => false,
      );
    }
  }

  void _showSessionDialog({
    required String title,
    required String message,
  }) {
    if (_isDialogOpen) return;
    if (navigatorKey.currentState == null && navigatorKey.currentContext == null) {
      return;
    }

    // Paksa tampilan langsung kembali ke Dashboard Admin sebelum pop-up muncul,
    // sehingga halaman/form/dialog admin apa pun yang sedang terbuka langsung hilang.
    _resetToAdminDashboardBeforeDialog();

    final context = navigatorKey.currentContext;
    if (context == null) return;

    _isDialogOpen = true;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return PopScope(
          canPop: false,
          child: AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                fontFamily: 'Inter',
              ),
            ),
            content: Text(
              message,
              textAlign: TextAlign.justify,
              style: const TextStyle(
                fontSize: 14,
                height: 1.45,
                fontFamily: 'Inter',
              ),
            ),
            actions: [
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                    _isDialogOpen = false;
                    _navigateToLogin();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Ke Halaman Login',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontFamily: 'Inter',
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ).whenComplete(() {
      _isDialogOpen = false;
    });
  }

  void _navigateToLogin() {
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;

    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const ModeSelectionScreen()),
      (route) => false,
    );
    navigator.push(
      MaterialPageRoute(builder: (_) => const AdminLoginScreen()),
    );
  }

  Map<String, dynamic>? _decodeJwtPayload(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final jsonMap = jsonDecode(decoded);
      if (jsonMap is Map<String, dynamic>) return jsonMap;
      return null;
    } catch (_) {
      return null;
    }
  }

  int? _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  void dispose() {
    _socketSub?.cancel();
    _socketSub = null;
    _connectionSub?.cancel();
    _connectionSub = null;
    if (_observerAttached) {
      WidgetsBinding.instance.removeObserver(this);
      _observerAttached = false;
    }
  }
}