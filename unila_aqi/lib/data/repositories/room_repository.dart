import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/room.dart';
import '../../core/constants/app_constants.dart';
import '../../core/services/session_guard_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/utils/concurrency_conflict.dart';

class RoomRepository {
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

  /// Ambil daftar ruangan.
  ///
  /// `GET /rooms` sekarang ikut mengirim `iotDeviceName` (nama device yang
  /// dikaitkan), sehingga pemanggil tidak perlu memanggil `GET /iot-devices`
  /// yang butuh login admin.
  Future<List<Room>> getRooms() async {
    try {
      print('📡 Fetching rooms from: ${AppConstants.apiBaseUrl}/rooms');

      final headers = await _getHeaders();

      final response = await http
          .get(
            Uri.parse('${AppConstants.apiBaseUrl}/rooms'),
            headers: headers,
          )
          .timeout(_timeout);

      print('📊 API Status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final jsonResponse = _tryDecodeJson(response.body);

        if (jsonResponse is Map && jsonResponse['success'] == true) {
          final List<dynamic> data = jsonResponse['data'];
          final rooms = data.map((json) => Room.fromJson(json)).toList();
          return rooms;
        }
        throw Exception(
          (jsonResponse is Map ? jsonResponse['message']?.toString() : null) ??
              'Gagal memuat daftar ruangan',
        );
      } else if (response.statusCode == 401) {
        final publicResponse = await http
            .get(
              Uri.parse('${AppConstants.apiBaseUrl}/rooms'),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
            )
            .timeout(_timeout);

        if (publicResponse.statusCode == 200) {
          final jsonResponse = _tryDecodeJson(publicResponse.body);
          if (jsonResponse is Map && jsonResponse['success'] == true) {
            final List<dynamic> data = jsonResponse['data'];
            return data.map((json) => Room.fromJson(json)).toList();
          }
        }

        if (publicResponse.statusCode >= 500) {
          throw Exception('Server unavailable (${publicResponse.statusCode})');
        }

        throw Exception(
            'Akses ditolak. Silakan login sebagai admin atau gunakan mode pengguna.');
      } else {
        _throwErrorResponse(response, 'Gagal memuat daftar ruangan');
      }
    } catch (e) {
      print('❌ Room Repository Error: $e');
      rethrow;
    }
  }

  Future<Room> getRoomById(String id) async {
    try {
      final headers = await _getHeaders();
      final response = await http
          .get(
            Uri.parse('${AppConstants.apiBaseUrl}/rooms/$id'),
            headers: headers,
          )
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final jsonResponse = _tryDecodeJson(response.body);
        if (jsonResponse is Map && jsonResponse['success'] == true) {
          return Room.fromJson(jsonResponse['data']);
        }
        throw Exception(
          (jsonResponse is Map ? jsonResponse['message']?.toString() : null) ??
              'Gagal memuat detail ruangan',
        );
      } else {
        _throwErrorResponse(response, 'Gagal memuat detail ruangan');
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<Room> createRoom({
    required String name,
    required String buildingId,
    String? iotDeviceId,
  }) async {
    try {
      final headers = await _getHeaders();
      final body = jsonEncode({
        'name': name,
        'buildingId': buildingId,
        'iotDeviceId': iotDeviceId,
      });

      final response = await http
          .post(
            Uri.parse('${AppConstants.apiBaseUrl}/rooms'),
            headers: headers,
            body: body,
          )
          .timeout(_timeout);

      if (response.statusCode == 201) {
        final jsonResponse = _tryDecodeJson(response.body);
        if (jsonResponse is Map && jsonResponse['success'] == true) {
          return Room.fromJson(jsonResponse['data']);
        }
        throw Exception(
          (jsonResponse is Map ? jsonResponse['message']?.toString() : null) ??
              'Gagal menambahkan ruangan',
        );
      } else {
        _throwErrorResponse(response, 'Gagal menambahkan ruangan');
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<Room> updateRoom({
    required String id,
    required String name,
    required String buildingId,
    String? iotDeviceId,
    DateTime? expectedLastEditedAt,
    bool includeExpectedLastEditedAt = false,
  }) async {
    lastUpdateNoChanges = false;
    try {
      final headers = await _getHeaders();
      final payload = <String, dynamic>{
        'name': name,
        'buildingId': buildingId,
        'iotDeviceId': iotDeviceId,
      };
      if (includeExpectedLastEditedAt || expectedLastEditedAt != null) {
        payload['expectedLastEditedAt'] =
            expectedLastEditedAt?.toUtc().toIso8601String();
      }
      final body = jsonEncode(payload);

      final response = await http
          .put(
            Uri.parse('${AppConstants.apiBaseUrl}/rooms/$id'),
            headers: headers,
            body: body,
          )
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final jsonResponse = _tryDecodeJson(response.body);
        if (jsonResponse is Map && jsonResponse['success'] == true) {
          lastUpdateNoChanges = jsonResponse['noChanges'] == true;
          return Room.fromJson(jsonResponse['data']);
        }
        throw Exception(
          (jsonResponse is Map ? jsonResponse['message']?.toString() : null) ??
              'Gagal memperbarui ruangan',
        );
      } else {
        _throwErrorResponse(response, 'Gagal memperbarui ruangan');
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<Room> updateRoomVisibility(
    String id,
    bool isVisibleOnDashboard,
  ) async {
    try {
      final headers = await _getHeaders();
      final response = await http
          .put(
            Uri.parse('${AppConstants.apiBaseUrl}/rooms/$id/visibility'),
            headers: headers,
            body: jsonEncode({
              'isVisibleOnDashboard': isVisibleOnDashboard,
            }),
          )
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final jsonResponse = _tryDecodeJson(response.body);
        if (jsonResponse is Map && jsonResponse['success'] == true) {
          return Room.fromJson(jsonResponse['data']);
        }
        throw Exception(
          (jsonResponse is Map ? jsonResponse['message']?.toString() : null) ??
              'Gagal memperbarui tampilan ruangan',
        );
      } else {
        _throwErrorResponse(response, 'Gagal memperbarui tampilan ruangan');
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<void> deleteRoom(String id) async {
    try {
      final headers = await _getHeaders();
      final response = await http
          .delete(
            Uri.parse('${AppConstants.apiBaseUrl}/rooms/$id'),
            headers: headers,
          )
          .timeout(_timeout);

      if (response.statusCode != 200) {
        _throwErrorResponse(response, 'Gagal menghapus ruangan');
      }
    } catch (e) {
      rethrow;
    }
  }
}
