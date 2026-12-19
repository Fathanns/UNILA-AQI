import 'package:flutter/material.dart';
import '../../core/services/auth_service.dart';

class AuthProvider with ChangeNotifier {
  final AuthService _authService = AuthService();

  Map<String, dynamic>? _currentUser;
  bool _isLoggedIn = false;
  bool _isLoading = false;

  Map<String, dynamic>? get currentUser => _currentUser;
  bool get isLoggedIn => _isLoggedIn;
  bool get isLoading => _isLoading;
  bool get isAdmin =>
      _currentUser?['role'] == 'admin' || _currentUser?['role'] == 'super_admin';
  bool get isSuperAdmin => _currentUser?['role'] == 'super_admin';
  String get roleLabel =>
      isSuperAdmin ? 'Super Admin' : (isAdmin ? 'Admin' : 'Pengunjung');

  /// True jika akun `admin` biasa masih memiliki minimal satu peringatan
  /// keamanan (username, password, atau email belum diperbarui/dikonfirmasi).
  bool get hasProfileSecurityWarning {
    if (!_isLoggedIn || _currentUser == null) return false;
    if (_currentUser!['role'] != 'admin') return false;
    final changedUsername = _currentUser!['hasChangedUsername'] != false;
    final changedPassword = _currentUser!['hasChangedPassword'] != false;
    final changedEmail = _currentUser!['hasChangedEmail'] != false;
    return !changedUsername || !changedPassword || !changedEmail;
  }

  /// Sinkronkan status flag peringatan keamanan ke SharedPreferences dan state provider.
  Future<void> updateSecurityFlags({
    bool? hasChangedUsername,
    bool? hasChangedPassword,
    bool? hasChangedEmail,
  }) async {
    await _authService.saveSecurityFlags(
      hasChangedUsername: hasChangedUsername,
      hasChangedPassword: hasChangedPassword,
      hasChangedEmail: hasChangedEmail,
    );
    if (_currentUser != null) {
      final updated = Map<String, dynamic>.from(_currentUser!);
      if (hasChangedUsername != null) {
        updated['hasChangedUsername'] = hasChangedUsername;
      }
      if (hasChangedPassword != null) {
        updated['hasChangedPassword'] = hasChangedPassword;
      }
      if (hasChangedEmail != null) {
        updated['hasChangedEmail'] = hasChangedEmail;
      }
      _currentUser = updated;
      notifyListeners();
    }
  }

  // Initialize auth state
  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    try {
      _isLoggedIn = await _authService.isLoggedIn();
      if (_isLoggedIn) {
        _currentUser = await _authService.getCurrentUser();
      }
    } catch (e) {
      _isLoggedIn = false;
      _currentUser = null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Login
  Future<void> login(String username, String password, String role) async {
    _isLoading = true;
    notifyListeners();

    try {
      final response = await _authService.loginAdmin(username, password);

      if (response['success'] == true) {
        _currentUser = response['user'];
        _isLoggedIn = true;
      } else {
        throw Exception(response['message'] ?? 'Login failed');
      }
    } catch (e) {
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Logout
  // FIXED: sebelumnya `rethrow` menyebabkan state lokal tidak ter-update
  // saat server error. Sekarang: error hanya di-log, state lokal direset
  // di `finally` agar user tetap bisa keluar dari aplikasi.
  Future<void> logout() async {
    _isLoading = true;
    notifyListeners();

    try {
      await _authService.logout();
    } catch (e) {
      debugPrint('❌ Logout error (server): $e');
    } finally {
      _currentUser = null;
      _isLoggedIn = false;
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Sinkronisasi state lokal saat sesi dicabut dari perangkat lain (tanpa
  /// memanggil endpoint /auth/logout agar tokenVersion tidak ikut naik lagi).
  void clearLocalSessionState() {
    _currentUser = null;
    _isLoggedIn = false;
    _isLoading = false;
    notifyListeners();
  }

  // Change password
  Future<void> changePassword(String oldPassword, String newPassword) async {
    _isLoading = true;
    notifyListeners();

    try {
      await _authService.changePassword(oldPassword, newPassword);
      await updateSecurityFlags(hasChangedPassword: true);
    } catch (e) {
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}