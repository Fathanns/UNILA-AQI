import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class StorageService {
  static final StorageService _instance = StorageService._internal();
  factory StorageService() => _instance;
  StorageService._internal();

  static const String _authTokenKey = 'auth_token';
  static const String _visitorModeKey = 'visitor_mode_active';

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  late SharedPreferences _prefs;
  bool _initialized = false;
  String? _cachedAuthToken;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _initialized = true;
    await _loadAndMigrateAuthToken();
  }

  Future<void> _ensureInitialized() async {
    if (!_initialized) {
      await init();
    }
  }

  /// Muat token dari penyimpanan terenkripsi (Android Keystore / iOS Keychain).
  /// Jika masih ada token lama di SharedPreferences plaintext, migrasi otomatis
  /// ke FlutterSecureStorage lalu hapus salinan plaintext-nya.
  Future<void> _loadAndMigrateAuthToken() async {
    try {
      final secureToken = await _secureStorage.read(key: _authTokenKey);
      if (secureToken != null && secureToken.isNotEmpty) {
        _cachedAuthToken = secureToken;
        if (_prefs.containsKey(_authTokenKey)) {
          await _prefs.remove(_authTokenKey);
        }
        return;
      }

      final legacyToken = _prefs.getString(_authTokenKey);
      if (legacyToken != null && legacyToken.isNotEmpty) {
        await _secureStorage.write(key: _authTokenKey, value: legacyToken);
        await _prefs.remove(_authTokenKey);
        _cachedAuthToken = legacyToken;
      } else {
        _cachedAuthToken = null;
      }
    } catch (e) {
      debugPrint('⚠️ Secure storage init warning: $e');
      _cachedAuthToken = null;
    }
  }

  // ============ SECURE AUTH TOKEN OPERATIONS ============

  Future<void> saveAuthToken(String token) async {
    await _ensureInitialized();
    _cachedAuthToken = token;
    await _secureStorage.write(key: _authTokenKey, value: token);
    if (_prefs.containsKey(_authTokenKey)) {
      await _prefs.remove(_authTokenKey);
    }
  }

  Future<String?> getAuthToken() async {
    await _ensureInitialized();
    if (_cachedAuthToken != null) {
      return _cachedAuthToken;
    }
    try {
      _cachedAuthToken = await _secureStorage.read(key: _authTokenKey);
    } catch (e) {
      debugPrint('⚠️ Secure storage read error: $e');
      _cachedAuthToken = null;
    }
    return _cachedAuthToken;
  }

  Future<void> deleteAuthToken() async {
    await _ensureInitialized();
    _cachedAuthToken = null;
    try {
      await _secureStorage.delete(key: _authTokenKey);
    } catch (e) {
      debugPrint('⚠️ Secure storage delete error: $e');
    }
    if (_prefs.containsKey(_authTokenKey)) {
      await _prefs.remove(_authTokenKey);
    }
  }

  // ============ VISITOR MODE SESSION ============

  Future<void> setVisitorMode(bool active) async {
    await _ensureInitialized();
    await _prefs.setBool(_visitorModeKey, active);
  }

  bool isVisitorMode() {
    if (!_initialized) return false;
    return _prefs.getBool(_visitorModeKey) ?? false;
  }

  // Socket.io connection settings
  Future<void> setSocketConnected(bool value) async {
    await _prefs.setBool('socket_connected', value);
  }

  bool getSocketConnected() {
    return _prefs.getBool('socket_connected') ?? false;
  }

  Future<void> setLastSocketConnection(DateTime date) async {
    await _prefs.setString('last_socket_connection', date.toIso8601String());
  }

  DateTime? getLastSocketConnection() {
    final value = _prefs.getString('last_socket_connection');
    return value != null ? DateTime.parse(value) : null;
  }

  // Room subscription management
  Future<void> addSubscribedRoom(String roomId) async {
    final rooms = getSubscribedRooms();
    if (!rooms.contains(roomId)) {
      rooms.add(roomId);
      await _prefs.setStringList('subscribed_rooms', rooms);
    }
  }

  Future<void> removeSubscribedRoom(String roomId) async {
    final rooms = getSubscribedRooms();
    rooms.remove(roomId);
    await _prefs.setStringList('subscribed_rooms', rooms);
  }

  List<String> getSubscribedRooms() {
    return _prefs.getStringList('subscribed_rooms') ?? [];
  }

  Future<void> clearSubscribedRooms() async {
    await _prefs.remove('subscribed_rooms');
  }

  // String operations (otomatis mengarahkan auth_token ke FlutterSecureStorage)
  Future<void> setString(String key, String value) async {
    if (key == _authTokenKey) {
      await saveAuthToken(value);
      return;
    }
    await _prefs.setString(key, value);
  }

  String? getString(String key) {
    if (key == _authTokenKey) {
      return _cachedAuthToken;
    }
    return _prefs.getString(key);
  }

  // Bool operations
  Future<void> setBool(String key, bool value) async {
    await _prefs.setBool(key, value);
  }

  bool getBool(String key, {bool defaultValue = false}) {
    return _prefs.getBool(key) ?? defaultValue;
  }

  // Int operations
  Future<void> setInt(String key, int value) async {
    await _prefs.setInt(key, value);
  }

  int getInt(String key, {int defaultValue = 0}) {
    return _prefs.getInt(key) ?? defaultValue;
  }

  // Double operations
  Future<void> setDouble(String key, double value) async {
    await _prefs.setDouble(key, value);
  }

  double getDouble(String key, {double defaultValue = 0.0}) {
    return _prefs.getDouble(key) ?? defaultValue;
  }

  // List operations
  Future<void> setStringList(String key, List<String> value) async {
    await _prefs.setStringList(key, value);
  }

  List<String> getStringList(String key, {List<String> defaultValue = const []}) {
    return _prefs.getStringList(key) ?? defaultValue;
  }

  // JSON operations
  Future<void> setJson(String key, Map<String, dynamic> value) async {
    await _prefs.setString(key, jsonEncode(value));
  }

  Map<String, dynamic>? getJson(String key) {
    final value = _prefs.getString(key);
    if (value != null) {
      return jsonDecode(value);
    }
    return null;
  }

  // Remove key
  Future<void> remove(String key) async {
    if (key == _authTokenKey) {
      await deleteAuthToken();
      return;
    }
    await _prefs.remove(key);
  }

  static const String changeHistoryCachePrefix = 'cache_change_history_';

  static const List<String> adminSessionCacheKeys = [
    'cache_profile',
    'cache_admin_users',
    'cache_iot_devices',
    'cache_rooms',
    'cache_buildings',
    'cache_dashboard_rooms',
  ];

  /// Hapus seluruh cache sensitif/khusus sesi admin, dashboard, dan historis perubahan
  /// agar tidak bocor ke akun lain atau ke Mode Pengunjung saat perangkat offline.
  Future<void> clearAdminSessionCaches() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in adminSessionCacheKeys) {
        await prefs.remove(key);
      }
      final historyKeys = prefs
          .getKeys()
          .where((key) => key.startsWith(changeHistoryCachePrefix))
          .toList();
      for (final key in historyKeys) {
        await prefs.remove(key);
      }
    } catch (_) {}
  }

  // Clear all data
  Future<void> clear() async {
    await deleteAuthToken();
    await _prefs.clear();
  }

  // Check if key exists
  bool containsKey(String key) {
    if (key == _authTokenKey) {
      return _cachedAuthToken != null && _cachedAuthToken!.isNotEmpty;
    }
    return _prefs.containsKey(key);
  }

  // Get all keys
  Set<String> getKeys() {
    return _prefs.getKeys();
  }
}