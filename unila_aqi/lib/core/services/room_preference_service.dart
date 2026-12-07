import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Menyimpan preferensi tampilan dashboard & notifikasi secara lokal
/// per perangkat menggunakan SharedPreferences.
///
/// Menggunakan pola blacklist (`_hiddenRoomIds`):
/// - Ruangan baru yang ditambahkan admin otomatis langsung tampil di dashboard.
/// - Hanya ruangan yang secara eksplisit dimatikan user yang masuk daftar hidden.
class RoomPreferenceService extends ChangeNotifier {
  static final RoomPreferenceService _instance =
      RoomPreferenceService._internal();
  factory RoomPreferenceService() => _instance;
  RoomPreferenceService._internal();

  static const String _hiddenRoomsKey = 'pref_hidden_room_ids';
  static const String _notificationsEnabledKey = 'pref_notifications_enabled';

  /// Hook opsional yang akan dipakai NotificationService (Tahap 4)
  /// untuk otomatis sinkronisasi FCM Topic setiap kali preferensi berubah.
  static Future<void> Function()? onPreferencesChanged;

  final Set<String> _hiddenRoomIds = <String>{};
  bool _notificationsEnabled = true;
  bool _initialized = false;

  Set<String> get hiddenRoomIds => Set<String>.unmodifiable(_hiddenRoomIds);
  bool get notificationsEnabled => _notificationsEnabled;
  bool get isInitialized => _initialized;

  Future<void> init() async {
    if (_initialized) return;
    final prefs = await SharedPreferences.getInstance();
    final savedHidden = prefs.getStringList(_hiddenRoomsKey) ?? <String>[];
    _hiddenRoomIds
      ..clear()
      ..addAll(savedHidden.where((id) => id.trim().isNotEmpty));
    _notificationsEnabled = prefs.getBool(_notificationsEnabledKey) ?? true;
    _initialized = true;
    notifyListeners();
  }

  /// Apakah ruangan ini dipilih untuk tampil di dashboard perangkat ini.
  bool isRoomVisible(String roomId) => !_hiddenRoomIds.contains(roomId);

  Future<void> setRoomVisible(String roomId, bool visible) async {
    await init();
    final changed = visible
        ? _hiddenRoomIds.remove(roomId)
        : _hiddenRoomIds.add(roomId);
    if (!changed) return;

    await _persistHiddenRooms();
    notifyListeners();
    await _triggerSyncHook();
  }

  Future<void> setRoomsVisible(Iterable<String> roomIds, bool visible) async {
    await init();
    bool changed = false;
    for (final id in roomIds) {
      if (id.trim().isEmpty) continue;
      final itemChanged =
          visible ? _hiddenRoomIds.remove(id) : _hiddenRoomIds.add(id);
      if (itemChanged) changed = true;
    }
    if (!changed) return;

    await _persistHiddenRooms();
    notifyListeners();
    await _triggerSyncHook();
  }

  Future<void> setNotificationsEnabled(bool enabled) async {
    await init();
    if (_notificationsEnabled == enabled) return;

    _notificationsEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_notificationsEnabledKey, enabled);
    notifyListeners();
    await _triggerSyncHook();
  }

  Future<void> _persistHiddenRooms() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_hiddenRoomsKey, _hiddenRoomIds.toList());
  }

  Future<void> _triggerSyncHook() async {
    final hook = onPreferencesChanged;
    if (hook != null) {
      try {
        await hook();
      } catch (e) {
        debugPrint('⚠️ Preference sync hook error: $e');
      }
    }
  }
}