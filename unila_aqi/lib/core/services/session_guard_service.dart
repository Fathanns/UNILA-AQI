import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../presentation/pages/auth/admin_login_screen.dart';
import '../../presentation/pages/auth/mode_selection_screen.dart';
import '../../presentation/providers/auth_provider.dart';
import 'api_service.dart';
import 'socket_service.dart';
import 'storage_service.dart';

/// Mendengarkan event pencabutan sesi (ganti/reset password) secara real-time
/// lewat Socket.IO, memverifikasi sesi saat koneksi pulih (jika sebelumnya
/// offline), dan menangani fallback HTTP 401 agar pop-up tetap muncul di
/// perangkat lain yang masih login.
class SessionGuardService {
  static final SessionGuardService _instance = SessionGuardService._internal();
  factory SessionGuardService() => _instance;
  SessionGuardService._internal();

  /// NavigatorKey global yang dipasang di MaterialApp (main.dart)
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  /// Flag sementara saat perangkat INI sedang menjalankan changePassword,
  /// agar pop-up tidak muncul di perangkat yang mengganti password itu sendiri.
  static bool isChangingPassword = false;

  StreamSubscription<Map<String, dynamic>>? _socketSub;
  StreamSubscription<bool>? _connectionSub;
  bool _isDialogOpen = false;
  DateTime? _lastSessionVerifyAt;

  /// Dialog konfirmasi logout bersama (dipakai di Profil Admin & Drawer)
  /// dengan gaya yang seragam dengan dialog force logout, tanpa ikon,
  /// tombol Batal berwarna biru, dan tombol Logout berwarna merah.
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
            ),
          ),
          content: Text(
            message,
            textAlign: TextAlign.justify,
            style: const TextStyle(fontSize: 14, height: 1.45),
          ),
          actions: [
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0066CC),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Batal',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFDC3545),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Logout',
                      style: TextStyle(fontWeight: FontWeight.w600),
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
  }

  Future<void> _verifyActiveSessionOnReconnect() async {
    if (isChangingPassword || _isDialogOpen) return;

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
        normalized.contains('inactive');

    if (isChangingPassword && !isExplicitSessionRevoked) return;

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
          'Sesi admin Anda di perangkat ini sudah tidak berlaku (kemungkinan karena password telah diganti/direset atau akun logout dari perangkat lain). Silakan login kembali.',
    );
  }

  Future<void> _handlePasswordChangedEvent(Map<String, dynamic> data) async {
    // Beri jeda singkat agar jika perangkat ini yang baru saja mengganti password,
    // response HTTP sempat menyimpan token baru sebelum pengecekan tokenVersion.
    await Future.delayed(const Duration(milliseconds: 600));

    if (isChangingPassword || _isDialogOpen) return;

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

    final reason = data['reason']?.toString() ?? 'change-password';
    final message = reason == 'reset-password'
        ? 'Password akun admin telah direset. Demi keamanan, sesi Anda di perangkat ini telah berakhir. Silakan login kembali menggunakan password baru.'
        : 'Password akun admin telah diganti. Demi keamanan, sesi Anda di perangkat ini telah berakhir. Silakan login kembali menggunakan password baru.';

    _showSessionDialog(
      title: 'Password Telah Berganti',
      message: message,
    );
  }

  Future<void> _clearLocalSession() async {
    await StorageService().deleteAuthToken();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user_id');
    await prefs.remove('username');
    await prefs.remove('role');
    await prefs.setBool('is_logged_in', false);

    // Sinkronkan state AuthProvider agar UI tidak mengira admin masih login
    final context = navigatorKey.currentContext;
    if (context != null) {
      try {
        Provider.of<AuthProvider>(context, listen: false)
            .clearLocalSessionState();
      } catch (_) {}
    }
  }

  void _showSessionDialog({
    required String title,
    required String message,
  }) {
    final context = navigatorKey.currentContext;
    if (context == null || _isDialogOpen) return;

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
              ),
            ),
            content: Text(
              message,
              textAlign: TextAlign.justify,
              style: const TextStyle(fontSize: 14, height: 1.45),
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
                    backgroundColor: const Color(0xFF0066CC),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Ke Halaman Login',
                    style: TextStyle(fontWeight: FontWeight.w600),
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
  }
}