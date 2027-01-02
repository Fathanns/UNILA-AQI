import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/repositories/profile_repository.dart';
import '../constants/app_constants.dart';
import 'api_service.dart';
import 'session_guard_service.dart';
import 'socket_service.dart';
import 'storage_service.dart';

class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  final ApiService _apiService = ApiService();
  final StorageService _storage = StorageService();

  Future<bool> isAdminRegistered() async {
    try {
      final response = await _apiService.checkAdminRegistered();
      return response['isRegistered'] ?? false;
    } catch (e) {
      return false;
    }
  }

  Future<Map<String, dynamic>> loginAdmin(String username, String password) async {
    try {
      final response = await _apiService.adminLogin(username, password);

      if (response['success'] == true) {
        await _saveAuthData(response);
        unawaited(SocketService().reconnectWithCurrentAuth());
      }

      return response;
    } catch (e) {
      rethrow;
    }
  }

  Future<void> _saveAuthData(Map<String, dynamic> response) async {
    final prefs = await SharedPreferences.getInstance();
    final previousUserId = prefs.getString('user_id');
    final newUserId = response['user']['id'].toString();

    // Bersihkan cache sesi lama jika akun yang login berbeda.
    if (previousUserId != newUserId) {
      await _storage.clearAdminSessionCaches();
    }

    final token = response['token'];
    if (token is String && token.isNotEmpty) {
      await _storage.saveAuthToken(token);
    }

    await prefs.setString('user_id', newUserId);
    await prefs.setString('name', (response['user']['name'] ?? '').toString().trim());
    await prefs.setString('username', response['user']['username'].toString());
    await prefs.setString('role', response['user']['role'].toString());
    await prefs.setBool(
      'has_changed_username',
      response['user']['hasChangedUsername'] != false,
    );
    await prefs.setBool(
      'has_changed_password',
      response['user']['hasChangedPassword'] != false,
    );
    await prefs.setBool(
      'has_changed_email',
      response['user']['hasChangedEmail'] != false,
    );
    await prefs.setBool('is_logged_in', true);
    await _storage.setVisitorMode(false);
  }

  Future<void> saveSecurityFlags({
    bool? hasChangedUsername,
    bool? hasChangedPassword,
    bool? hasChangedEmail,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (hasChangedUsername != null) {
      await prefs.setBool('has_changed_username', hasChangedUsername);
    }
    if (hasChangedPassword != null) {
      await prefs.setBool('has_changed_password', hasChangedPassword);
    }
    if (hasChangedEmail != null) {
      await prefs.setBool('has_changed_email', hasChangedEmail);
    }
  }

  Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    final loggedIn = prefs.getBool('is_logged_in') ?? false;
    if (!loggedIn) return false;

    final token = await _storage.getAuthToken();
    return token != null && token.isNotEmpty;
  }

  Future<void> clearLocalSession() async {
    await _storage.deleteAuthToken();
    await _storage.clearAdminSessionCaches();

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user_id');
    await prefs.remove('name');
    await prefs.remove('username');
    await prefs.remove('role');
    await prefs.remove('has_changed_username');
    await prefs.remove('has_changed_password');
    await prefs.remove('has_changed_email');
    await prefs.setBool('is_logged_in', false);
    await _storage.setVisitorMode(false);
  }

  bool _isJwtExpired(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return true;
      final normalized = base64Url.normalize(parts[1]);
      final payloadStr = utf8.decode(base64Url.decode(normalized));
      final payload = jsonDecode(payloadStr);
      if (payload is! Map || payload['exp'] == null) return false;
      final expSeconds = (payload['exp'] as num).toInt();
      final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      return nowSeconds >= expSeconds;
    } catch (_) {
      return true;
    }
  }

  Future<bool> hasValidAdminSession({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final loggedIn = prefs.getBool('is_logged_in') ?? false;
    final role = prefs.getString('role');
    if (!loggedIn || (role != 'admin' && role != 'super_admin')) return false;

    final token = await _storage.getAuthToken();
    if (token == null || token.isEmpty) {
      await clearLocalSession();
      return false;
    }

    if (_isJwtExpired(token)) {
      await clearLocalSession();
      return false;
    }

    try {
      final response = await http
          .get(
            Uri.parse('${AppConstants.apiBaseUrl}/auth/profile'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(timeout);

      if (response.statusCode == 200) {
        try {
          final decoded = jsonDecode(response.body);
          final userData = decoded is Map ? decoded['user'] : null;
          if (userData is Map) {
            if (userData['role'] != null) {
              await prefs.setString('role', userData['role'].toString());
            }
            if (userData['name'] != null) {
              await prefs.setString('name', userData['name'].toString().trim());
            }
            if (userData['username'] != null) {
              await prefs.setString('username', userData['username'].toString());
            }
            await prefs.setBool(
              'has_changed_username',
              userData['hasChangedUsername'] != false,
            );
            await prefs.setBool(
              'has_changed_password',
              userData['hasChangedPassword'] != false,
            );
            await prefs.setBool(
              'has_changed_email',
              userData['hasChangedEmail'] != false,
            );
          }
        } catch (_) {}
        return true;
      }
      if (response.statusCode == 401 || response.statusCode == 403) {
        await clearLocalSession();
        return false;
      }
      // Tetap izinkan masuk saat server 5xx sementara karena JWT lokal masih berlaku.
      return true;
    } catch (e) {
      // Tetap izinkan masuk saat offline/timeout karena JWT lokal belum kedaluwarsa.
      debugPrint('⚠️ Verifikasi sesi admin dilewati (offline/timeout): $e');
      return true;
    }
  }

  Future<Map<String, dynamic>> getCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();

    return {
      'id': prefs.getString('user_id'),
      'name': prefs.getString('name'),
      'username': prefs.getString('username'),
      'role': prefs.getString('role'),
      'hasChangedUsername': prefs.getBool('has_changed_username') ?? true,
      'hasChangedPassword': prefs.getBool('has_changed_password') ?? true,
      'hasChangedEmail': prefs.getBool('has_changed_email') ?? true,
    };
  }

  Future<String?> getToken() async {
    return await _storage.getAuthToken();
  }

  Future<void> logout() async {
    SessionGuardService.isLoggingOut = true;
    try {
      final token = await _storage.getAuthToken();
      if (token != null && token.isNotEmpty) {
        await _apiService.logout();
      }
    } catch (e) {
      // Tetap hapus sesi lokal meskipun perangkat sedang offline.
      debugPrint('⚠️ Server logout skipped: $e');
    } finally {
      await clearLocalSession();
      unawaited(SocketService().reconnectWithCurrentAuth());
      Future.delayed(const Duration(milliseconds: 900), () {
        SessionGuardService.isLoggingOut = false;
      });
    }
  }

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