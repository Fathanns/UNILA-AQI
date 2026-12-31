import 'dart:convert';
import 'package:http/http.dart' as http;
import 'session_guard_service.dart';
import 'storage_service.dart';
import '../utils/concurrency_conflict.dart';
import '../../core/constants/app_constants.dart';

class ApiService {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;
  ApiService._internal();

  static const String baseUrl = AppConstants.apiBaseUrl;
  static const Duration timeout = Duration(seconds: 30);
  static const Duration _offlineFastTimeout = Duration(seconds: 2);

  /// Callback opsional agar ServerStatusService langsung tersinkron
  /// setiap kali request API berhasil (2xx) atau gagal jaringan / 5xx.
  static void Function(bool online)? onServerStatusHint;

  /// Hint dari ServerStatusService apakah server saat ini sedang diketahui offline.
  /// Jika true, request memakai timeout cepat agar UI tidak menggantung lama.
  static bool Function()? isServerOfflineHint;

  Duration get _effectiveTimeout =>
      (isServerOfflineHint?.call() ?? false) ? _offlineFastTimeout : timeout;

  final http.Client _client = http.Client();

  Future<Map<String, String>> _getHeaders() async {
    final token = await StorageService().getAuthToken();

    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    if (token != null) {
      headers['Authorization'] = 'Bearer $token';
    }

    return headers;
  }

  Future<http.Response> _request(
    String method,
    String endpoint, {
    Map<String, dynamic>? body,
    Map<String, String>? queryParams,
  }) async {
    final headers = await _getHeaders();
    final uri =
        Uri.parse('$baseUrl/$endpoint').replace(queryParameters: queryParams);

    try {
      switch (method) {
        case 'GET':
          return await _client.get(uri, headers: headers).timeout(_effectiveTimeout);
        case 'POST':
          return await _client
              .post(
                uri,
                headers: headers,
                body: body != null ? jsonEncode(body) : null,
              )
              .timeout(_effectiveTimeout);
        case 'PUT':
          return await _client
              .put(
                uri,
                headers: headers,
                body: body != null ? jsonEncode(body) : null,
              )
              .timeout(_effectiveTimeout);
        case 'DELETE':
          return await _client.delete(uri, headers: headers).timeout(_effectiveTimeout);
        default:
          throw Exception('Unsupported HTTP method: $method');
      }
    } catch (e) {
      onServerStatusHint?.call(false);
      throw Exception('Network error: $e');
    }
  }

  Future<bool> checkServerHealth() async {
    try {
      final response = await _client
          .get(Uri.parse('$baseUrl/simple-test'))
          .timeout(const Duration(seconds: 2));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Cabut sesi JWT di server saat admin logout (POST /api/auth/logout).
  Future<void> logout() async {
    final token = await StorageService().getAuthToken();
    if (token == null || token.isEmpty) return;

    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };

    await _client
        .post(Uri.parse('$baseUrl/auth/logout'), headers: headers)
        .timeout(const Duration(seconds: 5));
  }

  Future<dynamic> get(String endpoint, {Map<String, String>? queryParams}) async {
    final response = await _request('GET', endpoint, queryParams: queryParams);
    return _handleResponse(response);
  }

  Future<dynamic> post(String endpoint, Map<String, dynamic> body) async {
    final response = await _request('POST', endpoint, body: body);
    final skipGuard = endpoint == 'auth/login' || endpoint == 'auth/register-admin';
    return _handleResponse(response, skipSessionGuard: skipGuard);
  }

  Future<dynamic> put(String endpoint, Map<String, dynamic> body) async {
    final response = await _request('PUT', endpoint, body: body);
    return _handleResponse(response);
  }

  Future<dynamic> delete(String endpoint) async {
    final response = await _request('DELETE', endpoint);
    return _handleResponse(response);
  }

  dynamic _handleResponse(http.Response response, {bool skipSessionGuard = false}) {
    final statusCode = response.statusCode;
    final responseBody = response.body;

    // Tangani 5xx (502/503/504/52x dari Nginx/Cloudflare saat server mati)
    // sebelum jsonDecode agar tidak melempar FormatException HTML.
    if (statusCode >= 500) {
      onServerStatusHint?.call(false);
      throw Exception('Server unavailable ($statusCode)');
    }

    if (statusCode >= 200 && statusCode < 300) {
      onServerStatusHint?.call(true);
    }

    try {
      final jsonResponse = jsonDecode(responseBody);

      if (statusCode >= 200 && statusCode < 300) {
        return jsonResponse;
      } else {
        final errorMessage = (jsonResponse is Map && jsonResponse['message'] != null)
            ? jsonResponse['message'].toString()
            : 'Request failed with status $statusCode';
        if (statusCode == 401 && !skipSessionGuard) {
          SessionGuardService().handleUnauthorizedResponse(message: errorMessage);
        }
        final conflict = ConcurrentEditConflictException.tryFromResponse(
          statusCode,
          jsonResponse,
        );
        if (conflict != null) {
          throw conflict;
        }
        throw Exception(errorMessage);
      }
    } catch (e) {
      if (statusCode >= 200 && statusCode < 300) {
        return responseBody;
      }
      if (e is FormatException) {
        onServerStatusHint?.call(false);
        throw Exception('Server unavailable ($statusCode)');
      }
      rethrow;
    }
  }

  // ==================== AUTH ENDPOINTS ====================
  Future<dynamic> checkAdminRegistered() async {
    return await get('auth/check-admin');
  }

  Future<dynamic> adminLogin(String username, String password) async {
    return await post('auth/login', {
      'username': username,
      'password': password,
      'role': 'admin',
    });
  }

  Future<dynamic> getUserProfile() async {
    return await get('auth/profile');
  }

  // ==================== SUPER ADMIN: KELOLA ADMIN ====================
  Future<dynamic> getAdminUsers() async {
    return await get('admin-users');
  }

  Future<dynamic> createAdminUser(Map<String, dynamic> data) async {
    return await post('admin-users', data);
  }

  Future<dynamic> updateAdminUser(String id, Map<String, dynamic> data) async {
    return await put('admin-users/$id', data);
  }

  Future<dynamic> updateAdminUserStatus(String id, bool isActive) async {
    return await put('admin-users/$id/status', {'isActive': isActive});
  }

  Future<dynamic> resetAdminUserPassword(String id, String newPassword) async {
    return await put('admin-users/$id/reset-password', {'newPassword': newPassword});
  }

  Future<dynamic> forceLogoutAdminUser(String id) async {
    return await post('admin-users/$id/force-logout', {});
  }

  Future<dynamic> deleteAdminUser(String id) async {
    return await delete('admin-users/$id');
  }

  // ==================== REAL DATA ENDPOINTS ====================

  Future<dynamic> getBuildings() async {
    return await get('buildings');
  }

  Future<dynamic> getBuildingById(String id) async {
    return await get('buildings/$id');
  }

  Future<dynamic> createBuilding(Map<String, dynamic> data) async {
    return await post('buildings', data);
  }

  Future<dynamic> updateBuilding(String id, Map<String, dynamic> data) async {
    return await put('buildings/$id', data);
  }

  Future<dynamic> deleteBuilding(String id) async {
    return await delete('buildings/$id');
  }

  Future<dynamic> getRooms() async {
    return await get('rooms');
  }

  Future<dynamic> getRoomById(String id) async {
    return await get('rooms/$id');
  }

  Future<dynamic> createRoom(Map<String, dynamic> data) async {
    return await post('rooms', data);
  }

  Future<dynamic> updateRoom(String id, Map<String, dynamic> data) async {
    return await put('rooms/$id', data);
  }

  Future<dynamic> deleteRoom(String id) async {
    return await delete('rooms/$id');
  }

  Future<dynamic> getIoTDevices() async {
    return await get('iot-devices');
  }

  Future<dynamic> getIoTDeviceById(String id) async {
    return await get('iot-devices/$id');
  }

  Future<dynamic> createIoTDevice(Map<String, dynamic> data) async {
    return await post('iot-devices', data);
  }

  Future<dynamic> updateIoTDevice(String id, Map<String, dynamic> data) async {
    return await put('iot-devices/$id', data);
  }

  Future<dynamic> deleteIoTDevice(String id) async {
    return await delete('iot-devices/$id');
  }

  // FIXED: sertakan statusCode di response agar pemanggil bisa membedakan
  // 401 (auth) vs 5xx (server error) vs network error.
  Future<dynamic> getSensorData(String roomId) async {
    try {
      final headers = await _getHeaders();

      final response = await _client.get(
        Uri.parse('$baseUrl/sensor-data/$roomId'),
        headers: headers,
      ).timeout(_effectiveTimeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        return {
          'success': false,
          'data': [],
          'error': 'Sensor data request failed: ${response.statusCode}',
          'statusCode': response.statusCode,
        };
      }
    } catch (e) {
      return {
        'success': false,
        'data': [],
        'error': e.toString(),
      };
    }
  }

  // ==================== TEST/DEBUG ENDPOINTS ====================
  Future<dynamic> getTestBuildings() async {
    return await get('test/buildings');
  }

  Future<dynamic> getTestRooms() async {
    return await get('test/rooms');
  }

  Future<dynamic> getTestStatus() async {
    return await get('test/status');
  }

  // ==================== UTILITY ENDPOINTS ====================
  Future<dynamic> seedSampleData() async {
    return await post('seed/seed', {});
  }

  Future<dynamic> clearSampleData() async {
    return await post('seed/clear', {});
  }

  Future<dynamic> syncBuildingNames() async {
    return await post('rooms/sync-building-names', {});
  }

  Future<dynamic> forceRefresh() async {
    try {
      final response = await _request('POST', 'force-refresh', body: {});
      final body = jsonDecode(response.body);

      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          body is Map &&
          body['success'] == true) {
        return body;
      }

      return {
        'success': false,
        'message': (body is Map ? body['message']?.toString() : null) ??
            'Force refresh failed (${response.statusCode})',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Gagal force refresh: $e',
      };
    }
  }

  Future<dynamic> forceRefreshRoom(String roomId) async {
    try {
      final response =
          await _request('POST', 'rooms/$roomId/force-refresh', body: {});
      final body = jsonDecode(response.body);

      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          body is Map &&
          body['success'] == true) {
        return body;
      }

      return {
        'success': false,
        'message': (body is Map ? body['message']?.toString() : null) ??
            'Force refresh room failed (${response.statusCode})',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Gagal force refresh ruangan: $e',
      };
    }
  }

  // FIXED: prefix error diubah dari 'Failed to fetch history data'
  // menjadi 'History request failed' agar tidak memicu false positive
  // di Helpers.isNetworkError. Sertakan statusCode agar pemanggil
  // dapat membedakan 401 (butuh login) vs error lain.
  Future<dynamic> getSensorHistory(String roomId, String date,
      {int interval = 30}) async {
    try {
      final headers = await _getHeaders();

      final response = await _client.get(
        Uri.parse(
            '$baseUrl/sensor-data/$roomId/history?date=$date&interval=$interval'),
        headers: headers,
      ).timeout(_effectiveTimeout);

      if (response.statusCode == 200) {
        onServerStatusHint?.call(true);
        final jsonResponse = jsonDecode(response.body);
        return jsonResponse;
      } else if (response.statusCode >= 500) {
        onServerStatusHint?.call(false);
        return {
          'success': false,
          'data': [],
          'error': 'Server unavailable (${response.statusCode})',
          'statusCode': response.statusCode,
        };
      } else {
        return {
          'success': false,
          'data': [],
          'error': 'History request failed: ${response.statusCode}',
          'statusCode': response.statusCode,
        };
      }
    } catch (e) {
      onServerStatusHint?.call(false);
      return {
        'success': false,
        'data': [],
        'error': e.toString(),
      };
    }
  }

  // FIXED: prefix error + statusCode (konsisten dengan method lain).
  Future<dynamic> get24HoursSensorData(String roomId) async {
    try {
      final headers = await _getHeaders();

      final response = await _client.get(
        Uri.parse('$baseUrl/sensor-data/$roomId'),
        headers: headers,
      ).timeout(_effectiveTimeout);

      if (response.statusCode == 200) {
        onServerStatusHint?.call(true);
        return jsonDecode(response.body);
      } else if (response.statusCode >= 500) {
        onServerStatusHint?.call(false);
        return {
          'success': false,
          'data': [],
          'error': 'Server unavailable (${response.statusCode})',
          'statusCode': response.statusCode,
        };
      } else {
        return {
          'success': false,
          'data': [],
          'error': '24h data request failed: ${response.statusCode}',
          'statusCode': response.statusCode,
        };
      }
    } catch (e) {
      onServerStatusHint?.call(false);
      return {
        'success': false,
        'data': [],
        'error': e.toString(),
      };
    }
  }

  Future<dynamic> forgotPassword(String username) async {
    return await post('auth/forgot-password', {'username': username});
  }

  Future<dynamic> resetPasswordWithCode({
    required String username,
    required String code,
    required String newPassword,
  }) async {
    return await post('auth/reset-password', {
      'username': username,
      'code': code,
      'newPassword': newPassword,
    });
  }

  Future<dynamic> resendResetCode(String username) async {
    return await post('auth/resend-reset-code', {'username': username});
  }

  void dispose() {
    _client.close();
  }

  Future<dynamic> getMonthlyTrend(
    String roomId, {
    required int year,
    required int month,
  }) async {
    try {
      final headers = await _getHeaders();

      final response = await _client.get(
        Uri.parse('$baseUrl/sensor-data/$roomId/monthly?year=$year&month=$month'),
        headers: headers,
      ).timeout(_effectiveTimeout);

      if (response.statusCode == 200) {
        onServerStatusHint?.call(true);
        return jsonDecode(response.body);
      } else if (response.statusCode >= 500) {
        onServerStatusHint?.call(false);
        return {
          'success': false,
          'error': 'Server unavailable (${response.statusCode})',
          'statusCode': response.statusCode,
        };
      } else {
        return {
          'success': false,
          'error': 'Monthly trend request failed: ${response.statusCode}',
          'statusCode': response.statusCode,
        };
      }
    } catch (e) {
      onServerStatusHint?.call(false);
      return {
        'success': false,
        'error': e.toString(),
      };
    }
  }

  Future<dynamic> getDailyHistory(
    String roomId, {
    required int year,
    required int month,
  }) async {
    try {
      final headers = await _getHeaders();

      final response = await _client.get(
        Uri.parse('$baseUrl/sensor-data/$roomId/daily?year=$year&month=$month'),
        headers: headers,
      ).timeout(_effectiveTimeout);

      if (response.statusCode == 200) {
        onServerStatusHint?.call(true);
        return jsonDecode(response.body);
      } else if (response.statusCode >= 500) {
        onServerStatusHint?.call(false);
        return {
          'success': false,
          'error': 'Server unavailable (${response.statusCode})',
          'statusCode': response.statusCode,
        };
      } else {
        return {
          'success': false,
          'error': 'Daily history request failed: ${response.statusCode}',
          'statusCode': response.statusCode,
        };
      }
    } catch (e) {
      onServerStatusHint?.call(false);
      return {
        'success': false,
        'error': e.toString(),
      };
    }
  }

  // ==================== CHANGE HISTORY ENDPOINTS ====================
  Future<dynamic> getBuildingChangeHistory(String buildingId) async {
    return await get('buildings/$buildingId/history');
  }

  Future<dynamic> getRoomChangeHistory(String roomId) async {
    return await get('rooms/$roomId/history');
  }

  Future<dynamic> getIoTDeviceChangeHistory(String deviceId) async {
    return await get('iot-devices/$deviceId/history');
  }
}
