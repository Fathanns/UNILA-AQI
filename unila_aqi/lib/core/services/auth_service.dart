import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/repositories/profile_repository.dart';
import 'api_service.dart';
import 'storage_service.dart';

class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  final ApiService _apiService = ApiService();
  final StorageService _storage = StorageService();

  // Check if admin is already registered
  Future<bool> isAdminRegistered() async {
    try {
      final response = await _apiService.checkAdminRegistered();
      return response['isRegistered'] ?? false;
    } catch (e) {
      return false;
    }
  }

  // Admin login
  Future<Map<String, dynamic>> loginAdmin(String username, String password) async {
    try {
      final response = await _apiService.adminLogin(username, password);

      if (response['success'] == true) {
        await _saveAuthData(response);
      }

      return response;
    } catch (e) {
      rethrow;
    }
  }

  // Save authentication data (token ke FlutterSecureStorage, metadata non-sensitif ke SharedPreferences)
  Future<void> _saveAuthData(Map<String, dynamic> response) async {
    final token = response['token'];
    if (token is String && token.isNotEmpty) {
      await _storage.saveAuthToken(token);
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user_id', response['user']['id'].toString());
    await prefs.setString('username', response['user']['username'].toString());
    await prefs.setString('role', response['user']['role'].toString());
    await prefs.setBool('is_logged_in', true);
  }

  // Check if user is logged in
  Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    final loggedIn = prefs.getBool('is_logged_in') ?? false;
    if (!loggedIn) return false;

    final token = await _storage.getAuthToken();
    return token != null && token.isNotEmpty;
  }

  // Get current user
  Future<Map<String, dynamic>> getCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();

    return {
      'id': prefs.getString('user_id'),
      'username': prefs.getString('username'),
      'role': prefs.getString('role'),
    };
  }

  // Get auth token (dari FlutterSecureStorage)
  Future<String?> getToken() async {
    return await _storage.getAuthToken();
  }

  // Logout (cabut sesi di server terlebih dahulu, lalu hapus kredensial lokal)
  Future<void> logout() async {
    try {
      await _apiService.logout();
    } catch (e) {
      // Tetap lanjutkan logout lokal meskipun perangkat sedang offline
      debugPrint('⚠️ Server logout skipped: $e');
    }

    await _storage.deleteAuthToken();

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user_id');
    await prefs.remove('username');
    await prefs.remove('role');
    await prefs.setBool('is_logged_in', false);
  }

  // Change password (delegasi ke ProfileRepository agar memanggil API asli & menyimpan token baru)
  Future<Map<String, dynamic>> changePassword(
    String oldPassword,
    String newPassword,
  ) async {
    final token = await getToken();
    if (token == null || token.isEmpty) {
      throw Exception('Not authenticated');
    }

    return await ProfileRepository().changePassword(
      oldPassword: oldPassword,
      newPassword: newPassword,
    );
  }
}