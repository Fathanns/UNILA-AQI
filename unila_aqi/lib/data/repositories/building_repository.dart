// File: lib/data/repositories/building_repository.dart

import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/building.dart';
import '../../core/constants/app_constants.dart';
import '../../core/services/session_guard_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/utils/concurrency_conflict.dart';

class BuildingRepository {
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

  // Get all buildings
  Future<List<Building>> getBuildings() async {
    try {
      print('📡 Fetching buildings from: ${AppConstants.apiBaseUrl}/buildings');

      final headers = await _getHeaders();
      print('🔑 Token available: ${headers.containsKey('Authorization')}');

      final response = await http
          .get(
            Uri.parse('${AppConstants.apiBaseUrl}/buildings'),
            headers: headers,
          )
          .timeout(_timeout);

      print('📊 Response status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final jsonResponse = _tryDecodeJson(response.body);
        if (jsonResponse is Map && jsonResponse['success'] == true) {
          final List<dynamic> data = jsonResponse['data'];
          final buildings = data.map((json) => Building.fromJson(json)).toList();

          print('🎯 Loaded ${buildings.length} buildings');
          return buildings;
        }
        throw Exception(
          (jsonResponse is Map ? jsonResponse['message']?.toString() : null) ??
              'Gagal memuat daftar gedung',
        );
      } else if (response.statusCode == 401) {
        // Try without token (public access)
        print('⚠️ Token invalid, trying public access...');

        final publicResponse = await http
            .get(
              Uri.parse('${AppConstants.apiBaseUrl}/buildings'),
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
            return data.map((json) => Building.fromJson(json)).toList();
          }
        }

        if (publicResponse.statusCode >= 500) {
          throw Exception('Server unavailable (${publicResponse.statusCode})');
        }

        throw Exception('Sesi login Anda telah berakhir. Silakan login kembali.');
      } else if (response.statusCode == 404) {
        throw Exception('Data gedung tidak ditemukan.');
      } else {
        _throwErrorResponse(response, 'Gagal memuat daftar gedung');
      }
    } catch (e) {
      print('❌ Building repository error: $e');
      rethrow;
    }
  }

  // Get building by ID
  Future<Building> getBuildingById(String id) async {
    try {
      final headers = await _getHeaders();
      final response = await http
          .get(
            Uri.parse('${AppConstants.apiBaseUrl}/buildings/$id'),
            headers: headers,
          )
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final jsonResponse = _tryDecodeJson(response.body);
        if (jsonResponse is Map && jsonResponse['success'] == true) {
          return Building.fromJson(jsonResponse['data']);
        }
        throw Exception(
          (jsonResponse is Map ? jsonResponse['message']?.toString() : null) ??
              'Gagal memuat detail gedung',
        );
      } else if (response.statusCode == 404) {
        throw Exception('Gedung tidak ditemukan.');
      } else {
        _throwErrorResponse(response, 'Gagal memuat detail gedung');
      }
    } catch (e) {
      rethrow;
    }
  }

  // Create building
  Future<Building> createBuilding({
    required String name,
    String? code,
    String? description,
  }) async {
    try {
      final headers = await _getHeaders();
      final body = jsonEncode({
        'name': name,
        'code': code,
        'description': description,
      });

      print('📤 Creating building: $name');
      print('📤 Request body: $body');

      final response = await http
          .post(
            Uri.parse('${AppConstants.apiBaseUrl}/buildings'),
            headers: headers,
            body: body,
          )
          .timeout(_timeout);

      print('📊 Create response: ${response.statusCode}');
      print('📄 Response body: ${response.body}');

      if (response.statusCode == 201) {
        final jsonResponse = _tryDecodeJson(response.body);
        if (jsonResponse is Map && jsonResponse['success'] == true) {
          return Building.fromJson(jsonResponse['data']);
        }
        throw Exception(
          (jsonResponse is Map ? jsonResponse['message']?.toString() : null) ??
              'Gagal menambahkan gedung',
        );
      } else {
        _throwErrorResponse(response, 'Gagal menambahkan gedung');
      }
    } catch (e) {
      rethrow;
    }
  }

  // Update building
  Future<Building> updateBuilding({
    required String id,
    required String name,
    String? code,
    String? description,
    DateTime? expectedLastEditedAt,
    bool includeExpectedLastEditedAt = false,
  }) async {
    lastUpdateNoChanges = false;
    try {
      final headers = await _getHeaders();
      final payload = <String, dynamic>{
        'name': name,
        'code': code,
        'description': description,
      };
      if (includeExpectedLastEditedAt || expectedLastEditedAt != null) {
        payload['expectedLastEditedAt'] =
            expectedLastEditedAt?.toUtc().toIso8601String();
      }
      final body = jsonEncode(payload);

      final response = await http
          .put(
            Uri.parse('${AppConstants.apiBaseUrl}/buildings/$id'),
            headers: headers,
            body: body,
          )
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final jsonResponse = _tryDecodeJson(response.body);
        if (jsonResponse is Map && jsonResponse['success'] == true) {
          lastUpdateNoChanges = jsonResponse['noChanges'] == true;
          return Building.fromJson(jsonResponse['data']);
        }
        throw Exception(
          (jsonResponse is Map ? jsonResponse['message']?.toString() : null) ??
              'Gagal memperbarui gedung',
        );
      } else {
        _throwErrorResponse(response, 'Gagal memperbarui gedung');
      }
    } catch (e) {
      rethrow;
    }
  }

  // Delete building
  Future<void> deleteBuilding(String id) async {
    try {
      final headers = await _getHeaders();
      final response = await http
          .delete(
            Uri.parse('${AppConstants.apiBaseUrl}/buildings/$id'),
            headers: headers,
          )
          .timeout(_timeout);

      print('🗑️ Delete building response: ${response.statusCode}');
      print('📄 Delete response body: ${response.body}');

      if (response.statusCode != 200) {
        _throwErrorResponse(response, 'Gagal menghapus gedung');
      }
    } catch (e) {
      rethrow;
    }
  }
}
