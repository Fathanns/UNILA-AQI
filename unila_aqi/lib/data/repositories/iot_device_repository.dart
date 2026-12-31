import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/iot_device.dart';
import '../../core/constants/app_constants.dart';
import '../../core/services/session_guard_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/utils/concurrency_conflict.dart';

class IoTDeviceRepository {
  static const Duration _timeout = Duration(seconds: 30);
  final StorageService _storage = StorageService();
  bool lastUpdateNoChanges = false;

  Future<String?> _getToken() async {
    return _storage.getString('auth_token');
  }

  Future<Map<String, String>> _getHeaders() async {
    final token = await _getToken();

    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    if (token != null) {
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

  Never _throwErrorResponse(http.Response response, String fallback) {
    if (response.statusCode >= 500) {
      throw Exception('Server unavailable (${response.statusCode})');
    }
    final parsed = _tryDecodeJson(response.body);
    final msg = (parsed is Map && parsed['message'] != null)
        ? parsed['message'].toString().trim()
        : '';
    if (response.statusCode == 401) {
      SessionGuardService().handleUnauthorizedResponse(message: msg);
    }
    final conflict = ConcurrentEditConflictException.tryFromResponse(
      response.statusCode,
      parsed,
    );
    if (conflict != null) {
      throw conflict;
    }
    if (msg.isNotEmpty) {
      throw Exception(msg);
    }
    if (parsed == null) {
      throw Exception('Server unavailable (${response.statusCode})');
    }
    throw Exception(fallback);
  }

  Future<List<IoTDevice>> getDevices({bool live = false}) async {
    try {
      final headers = await _getHeaders();
      final url =
          '${AppConstants.apiBaseUrl}/iot-devices${live ? '?live=true' : ''}';

      final response = await http
          .get(
            Uri.parse(url),
            headers: headers,
          )
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final jsonResponse = _tryDecodeJson(response.body);
        if (jsonResponse is Map && jsonResponse['success'] == true) {
          final List<dynamic> data = jsonResponse['data'];
          return data.map((json) => IoTDevice.fromJson(json)).toList();
        }
        throw Exception(
          (jsonResponse is Map ? jsonResponse['message']?.toString() : null) ??
              'Gagal memuat daftar device',
        );
      } else {
        _throwErrorResponse(response, 'Gagal memuat daftar device');
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<IoTDevice> getDeviceById(String id) async {
    try {
      final headers = await _getHeaders();
      final response = await http
          .get(
            Uri.parse('${AppConstants.apiBaseUrl}/iot-devices/$id'),
            headers: headers,
          )
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final jsonResponse = _tryDecodeJson(response.body);
        if (jsonResponse is Map && jsonResponse['success'] == true) {
          return IoTDevice.fromJson(jsonResponse['data']);
        }
        throw Exception(
          (jsonResponse is Map ? jsonResponse['message']?.toString() : null) ??
              'Gagal memuat detail device',
        );
      } else {
        _throwErrorResponse(response, 'Gagal memuat detail device');
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<IoTDevice> createDevice({
    required String name,
    String? description,
    required String apiEndpoint,
  }) async {
    try {
      final headers = await _getHeaders();
      final body = jsonEncode({
        'name': name,
        'description': description,
        'apiEndpoint': apiEndpoint,
      });

      final response = await http
          .post(
            Uri.parse('${AppConstants.apiBaseUrl}/iot-devices'),
            headers: headers,
            body: body,
          )
          .timeout(_timeout);

      if (response.statusCode == 201) {
        final jsonResponse = _tryDecodeJson(response.body);
        if (jsonResponse is Map && jsonResponse['success'] == true) {
          return IoTDevice.fromJson(jsonResponse['data']);
        }
        throw Exception(
          (jsonResponse is Map ? jsonResponse['message']?.toString() : null) ??
              'Gagal menambahkan device',
        );
      } else {
        _throwErrorResponse(response, 'Gagal menambahkan device');
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<IoTDevice> updateDevice({
    required String id,
    required String name,
    String? description,
    required String apiEndpoint,
    DateTime? expectedLastEditedAt,
    bool includeExpectedLastEditedAt = false,
  }) async {
    lastUpdateNoChanges = false;
    try {
      final headers = await _getHeaders();
      final payload = <String, dynamic>{
        'name': name,
        'description': description,
        'apiEndpoint': apiEndpoint,
      };
      if (includeExpectedLastEditedAt || expectedLastEditedAt != null) {
        payload['expectedLastEditedAt'] =
            expectedLastEditedAt?.toUtc().toIso8601String();
      }
      final body = jsonEncode(payload);

      final response = await http
          .put(
            Uri.parse('${AppConstants.apiBaseUrl}/iot-devices/$id'),
            headers: headers,
            body: body,
          )
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final jsonResponse = _tryDecodeJson(response.body);
        if (jsonResponse is Map && jsonResponse['success'] == true) {
          lastUpdateNoChanges = jsonResponse['noChanges'] == true;
          return IoTDevice.fromJson(jsonResponse['data']);
        }
        throw Exception(
          (jsonResponse is Map ? jsonResponse['message']?.toString() : null) ??
              'Gagal memperbarui device',
        );
      } else {
        _throwErrorResponse(response, 'Gagal memperbarui device');
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<void> deleteDevice(String id) async {
    try {
      final headers = await _getHeaders();
      final response = await http
          .delete(
            Uri.parse('${AppConstants.apiBaseUrl}/iot-devices/$id'),
            headers: headers,
          )
          .timeout(_timeout);

      if (response.statusCode != 200) {
        _throwErrorResponse(response, 'Gagal menghapus device');
      }
    } catch (e) {
      rethrow;
    }
  }
}
