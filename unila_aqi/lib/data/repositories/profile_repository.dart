import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../core/constants/app_constants.dart';
import '../../core/services/session_guard_service.dart';
import '../../core/services/socket_service.dart';
import '../../core/services/storage_service.dart';

class ProfileRepository {
  static const Duration _timeout = Duration(seconds: 30);
  final StorageService _storage = StorageService();

  Future<Map<String, String>> _getHeaders() async {
    final token = await _storage.getAuthToken();
    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  dynamic _tryDecodeJson(String body) {
    if (body.trim().isEmpty) return null;
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _handleResponse(
    http.Response response,
    String fallbackMessage,
  ) {
    if (response.statusCode >= 500) {
      throw Exception('Server unavailable (${response.statusCode})');
    }

    final parsed = _tryDecodeJson(response.body);
    if (response.statusCode == 200 &&
        parsed is Map<String, dynamic> &&
        parsed['success'] == true) {
      return parsed;
    }

    final msg = (parsed is Map && parsed['message'] != null)
        ? parsed['message'].toString().trim()
        : '';
    if (response.statusCode == 401) {
      SessionGuardService().handleUnauthorizedResponse(message: msg);
    }
    if (msg.isNotEmpty) {
      throw Exception(msg);
    }

    if (parsed == null) {
      throw Exception('Server unavailable (${response.statusCode})');
    }

    throw Exception(fallbackMessage);
  }

  Future<Map<String, dynamic>> requestEmailChangeCode(String newEmail) async {
    final headers = await _getHeaders();

    final response = await http
        .post(
          Uri.parse('${AppConstants.apiBaseUrl}/auth/request-email-change'),
          headers: headers,
          body: jsonEncode({'newEmail': newEmail}),
        )
        .timeout(_timeout);

    return _handleResponse(response, 'Gagal mengirim kode verifikasi');
  }

  Future<Map<String, dynamic>> getProfile() async {
    final headers = await _getHeaders();
    final response = await http
        .get(
          Uri.parse('${AppConstants.apiBaseUrl}/auth/profile'),
          headers: headers,
        )
        .timeout(_timeout);

    return _handleResponse(response, 'Gagal memuat profil');
  }

  Future<Map<String, dynamic>> confirmEmail() async {
    final headers = await _getHeaders();
    final response = await http
        .put(
          Uri.parse('${AppConstants.apiBaseUrl}/auth/confirm-email'),
          headers: headers,
        )
        .timeout(_timeout);

    return _handleResponse(response, 'Gagal mengonfirmasi alamat email');
  }

  Future<Map<String, dynamic>> updateProfile({
    String? name,
    required String username,
    String? email,
    String? emailChangeCode,
  }) async {
    SessionGuardService.isChangingPassword = true;
    try {
      final headers = await _getHeaders();

      final response = await http
          .put(
            Uri.parse('${AppConstants.apiBaseUrl}/auth/profile'),
            headers: headers,
            body: jsonEncode({
              if (name != null) 'name': name,
            'username': username,
              'email': email,
              if (emailChangeCode != null) 'emailChangeCode': emailChangeCode,
            }),
          )
          .timeout(_timeout);

      final result = _handleResponse(response, 'Gagal memperbarui profil');

      // Simpan token baru agar sesi di perangkat ini tetap aktif
      // sementara perangkat lain langsung menerima pop-up & dicabut sesinya.
      final newToken = result['token'];
      if (newToken is String && newToken.isNotEmpty) {
        await _storage.saveAuthToken(newToken);
        unawaited(SocketService().reconnectWithCurrentAuth());
      }

      return result;
    } finally {
      Future.delayed(const Duration(seconds: 1), () {
        SessionGuardService.isChangingPassword = false;
      });
    }
  }

  Future<Map<String, dynamic>> changePassword({
    required String oldPassword,
    required String newPassword,
  }) async {
    SessionGuardService.isChangingPassword = true;
    try {
      final headers = await _getHeaders();
      final response = await http
          .put(
            Uri.parse('${AppConstants.apiBaseUrl}/auth/change-password'),
            headers: headers,
            body: jsonEncode({
              'oldPassword': oldPassword,
              'newPassword': newPassword,
            }),
          )
          .timeout(_timeout);

      final result = _handleResponse(response, 'Gagal mengubah password');

      // Simpan token baru dari backend agar sesi di perangkat ini tetap aktif
      // sementara semua perangkat lain menerima pop-up dan dicabut sesinya.
      final newToken = result['token'];
      if (newToken is String && newToken.isNotEmpty) {
        await _storage.saveAuthToken(newToken);
        unawaited(SocketService().reconnectWithCurrentAuth());
      }

      return result;
    } finally {
      Future.delayed(const Duration(seconds: 1), () {
        SessionGuardService.isChangingPassword = false;
      });
    }
  }
}