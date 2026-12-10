import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/models/room.dart';
import '../../data/repositories/room_repository.dart';
import '../../presentation/pages/room/room_detail_screen.dart';
import '../../presentation/providers/auth_provider.dart';
import '../../presentation/providers/room_provider.dart';
import 'auth_service.dart';
import 'room_preference_service.dart';
import 'storage_service.dart';

const String _bgAndroidChannelId = 'unila_aqi_alerts';
const String _bgAndroidChannelName = 'Peringatan Kualitas Udara';
const String _bgAndroidChannelDesc =
    'Notifikasi saat ISPU ruangan memasuki kategori Tidak Sehat atau lebih tinggi.';
const String _prefNotificationsEnabledKey = 'pref_notifications_enabled';
const String _prefHiddenRoomsKey = 'pref_hidden_room_ids';

/// Handler pesan FCM ketika aplikasi berada di background atau terminated.
/// Dengan payload data-only dari backend, handler ini memastikan preferensi
/// notifikasi (`pref_notifications_enabled` & `pref_hidden_room_ids`) selalu
/// dipatuhi secara instan sebelum menampilkan notifikasi ke perangkat.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();

    // Jika pesan membawa notification payload bawaan Android, sistem sudah
    // menampilkannya sehingga tidak perlu tampilkan duplikat dari local notif.
    if (message.notification != null) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final notificationsEnabled =
        prefs.getBool(_prefNotificationsEnabledKey) ?? true;
    if (!notificationsEnabled) {
      debugPrint('🔕 Notifikasi background diabaikan (nonaktif di preferensi)');
      return;
    }

    final data = message.data;
    final type = data['type']?.toString() ?? '';
    final roomId = data['roomId']?.toString() ?? '';
    final rawTitle = data['title']?.toString().trim() ?? '';
    final rawBody = data['body']?.toString().trim() ?? '';
    final roomName = data['roomName']?.toString().trim() ?? '';
    final aqi = data['aqi']?.toString().trim() ?? '';

    final hasContent = rawTitle.isNotEmpty || rawBody.isNotEmpty;
    final isValidAqiAlert = type == 'aqi_alert' &&
        roomId.isNotEmpty &&
        (roomName.isNotEmpty || aqi.isNotEmpty);
    if (!hasContent && !isValidAqiAlert) return;

    final hiddenRooms = prefs.getStringList(_prefHiddenRoomsKey) ?? <String>[];
    if (roomId.isNotEmpty && hiddenRooms.contains(roomId)) {
      debugPrint('🔕 Notifikasi background diabaikan (ruangan disembunyikan)');
      return;
    }

    final title = rawTitle.isNotEmpty
        ? rawTitle
        : (roomName.isNotEmpty ? 'Peringatan Udara • $roomName' : 'JTE Air Quality Index');
    final body = rawBody.isNotEmpty
        ? rawBody
        : (aqi.isNotEmpty
            ? 'ISPU $aqi — Periksa kualitas udara ruangan.'
            : 'Periksa kualitas udara ruangan.');

    final localNotifications = FlutterLocalNotificationsPlugin();
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await localNotifications.initialize(
      settings: const InitializationSettings(android: androidInit),
    );

    const channel = AndroidNotificationChannel(
      _bgAndroidChannelId,
      _bgAndroidChannelName,
      description: _bgAndroidChannelDesc,
      importance: Importance.max,
      playSound: true,
    );
    final androidPlugin =
        localNotifications.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(channel);

    final notificationId =
        roomId.isNotEmpty ? roomId.hashCode : message.hashCode;

    await localNotifications.show(
      id: notificationId,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _bgAndroidChannelId,
          _bgAndroidChannelName,
          channelDescription: _bgAndroidChannelDesc,
          importance: Importance.max,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
          playSound: true,
          styleInformation: BigTextStyleInformation(
            body,
            contentTitle: title,
          ),
        ),
      ),
      payload: jsonEncode(data),
    );
  } catch (e) {
    debugPrint('⚠️ Firebase background handler error: $e');
  }
}

/// Mengelola Firebase Cloud Messaging (FCM), local heads-up notification,
/// sinkronisasi topic per ruangan (`room_<roomId>`), dan navigasi ke
/// `RoomDetailScreen` saat notifikasi diketuk.
class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  static const String androidChannelId = _bgAndroidChannelId;
  static const String androidChannelName = _bgAndroidChannelName;
  static const String androidChannelDesc = _bgAndroidChannelDesc;
  static const String _subscribedTopicsKey = 'fcm_subscribed_topics';
  static const String _permissionRequestedKey = 'fcm_permission_requested';
  static const String _roomsCacheKey = 'cache_dashboard_rooms';

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  GlobalKey<NavigatorState>? _navigatorKey;
  bool _initialized = false;
  bool _fcmAvailable = false;
  String? _pendingRoomId;
  Map<String, dynamic>? _pendingRoomData;
  Room? _initialRoom;
  List<Room> _knownRooms = <Room>[];
  Set<String> _subscribedTopics = <String>{};

  bool _isSyncing = false;
  bool _resyncRequested = false;

  bool get isAvailable => _fcmAvailable;

  /// Mengambil objek `Room` awal bila aplikasi diluncurkan dari ketukan
  /// notifikasi pada kondisi tertutup (terminated), lalu mengosongkannya.
  Room? takeInitialRoom() {
    final room = _initialRoom;
    _initialRoom = null;
    return room;
  }

  static String sanitizeTopic(String roomId) {
    final cleaned = roomId.replaceAll(RegExp(r'[^a-zA-Z0-9-_.~%]'), '');
    return 'room_$cleaned';
  }

  Future<void> init({GlobalKey<NavigatorState>? navigatorKey}) async {
    _navigatorKey = navigatorKey ?? _navigatorKey;
    if (_initialized) return;
    _initialized = true;

    try {
      await Firebase.initializeApp();
      _fcmAvailable = true;
    } catch (e) {
      _fcmAvailable = false;
      debugPrint(
        '⚠️ Firebase belum terkonfigurasi di Android (google-services.json): $e',
      );
      return;
    }

    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    await _initLocalNotifications();
    await _requestPermissions();
    await _loadSavedTopics();

    await FirebaseMessaging.instance
        .setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    // Hubungkan hook sinkronisasi dari RoomPreferenceService
    RoomPreferenceService.onPreferencesChanged = syncTopicsFromCurrentState;

    // Foreground push: tampilkan heads-up notification lokal
    FirebaseMessaging.onMessage.listen(_handleForegroundMessage);

    // App dibuka dari background dengan mengetuk notifikasi FCM
    FirebaseMessaging.onMessageOpenedApp.listen(_handleMessageOpenedApp);

    // App dibuka dari kondisi terminated dengan mengetuk notifikasi
    // (mendukung baik FCM system notification maupun local notification data-only).
    await _resolveTerminatedNotificationLaunch();

    // Sinkronkan ulang topic segera saat startup bila notifikasi dimatikan
    final prefService = RoomPreferenceService();
    await prefService.init();
    if (!prefService.notificationsEnabled && _subscribedTopics.isNotEmpty) {
      unawaited(syncTopicsFromCurrentState());
    }

    debugPrint('✅ NotificationService (FCM) ready');
  }

  Future<void> _resolveTerminatedNotificationLaunch() async {
    // 1. Cek launch dari FCM system notification (fallback kompatibilitas)
    final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
    if (initialMessage != null) {
      final roomId = initialMessage.data['roomId']?.toString() ?? '';
      if (roomId.isNotEmpty) {
        _initialRoom = await _resolveRoom(
          roomId,
          fallbackData: initialMessage.data,
          timeout: const Duration(seconds: 3),
        );
        return;
      }
    }

    // 2. Cek launch dari local notification (pesan FCM data-only di background/terminated)
    try {
      final launchDetails =
          await _localNotifications.getNotificationAppLaunchDetails();
      if (launchDetails != null && launchDetails.didNotificationLaunchApp) {
        final payload = launchDetails.notificationResponse?.payload;
        if (payload != null && payload.isNotEmpty) {
          final decoded = jsonDecode(payload);
          if (decoded is Map) {
            final map = Map<String, dynamic>.from(decoded);
            final roomId = map['roomId']?.toString() ?? '';
            if (roomId.isNotEmpty) {
              _initialRoom = await _resolveRoom(
                roomId,
                fallbackData: map,
                timeout: const Duration(seconds: 3),
              );
            }
          }
        }
      }
    } catch (e) {
      debugPrint('⚠️ Gagal membaca detail launch notifikasi lokal: $e');
    }
  }

  Future<void> _initLocalNotifications() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);

    await _localNotifications.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        final payload = response.payload;
        if (payload == null || payload.isEmpty) return;
        try {
          final decoded = jsonDecode(payload);
          if (decoded is Map) {
            final map = Map<String, dynamic>.from(decoded);
            final roomId = map['roomId']?.toString();
            if (roomId != null && roomId.isNotEmpty) {
              _openRoomDetail(roomId, fallbackData: map);
            }
          }
        } catch (e) {
          debugPrint('⚠️ Gagal parse payload notifikasi lokal: $e');
        }
      },
    );

    const channel = AndroidNotificationChannel(
      androidChannelId,
      androidChannelName,
      description: androidChannelDesc,
      importance: Importance.max,
      playSound: true,
    );

    final androidPlugin =
        _localNotifications.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(channel);
  }

  Future<void> _requestPermissions() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final alreadyRequested = prefs.getBool(_permissionRequestedKey) ?? false;
      if (alreadyRequested) return;

      // Cukup panggil satu kali melalui FirebaseMessaging karena di Android 13+
      // fungsi ini sudah meminta izin POST_NOTIFICATIONS yang sama dengan
      // flutter_local_notifications (memanggil keduanya memicu 2x popup saat ditolak).
      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      await prefs.setBool(_permissionRequestedKey, true);
    } catch (e) {
      debugPrint('⚠️ Gagal meminta izin notifikasi: $e');
    }
  }

  Future<void> _loadSavedTopics() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_subscribedTopicsKey) ?? <String>[];
      _subscribedTopics = saved.where((t) => t.isNotEmpty).toSet();
    } catch (_) {
      _subscribedTopics = <String>{};
    }
  }

  Future<void> _saveTopics() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _subscribedTopicsKey,
        _subscribedTopics.toList(),
      );
    } catch (_) {}
  }

  Future<void> _handleForegroundMessage(RemoteMessage message) async {
    final prefService = RoomPreferenceService();
    await prefService.init();

    if (!prefService.notificationsEnabled) return;

    final data = message.data;
    final type = data['type']?.toString() ?? '';
    final roomId = data['roomId']?.toString() ?? '';
    final notifTitle = (message.notification?.title ?? data['title']?.toString() ?? '').trim();
    final notifBody = (message.notification?.body ?? data['body']?.toString() ?? '').trim();
    final roomName = data['roomName']?.toString().trim() ?? '';
    final aqi = data['aqi']?.toString().trim() ?? '';

    // Abaikan pesan FCM kosong / internal / tanpa konten notifikasi agar tidak
    // memunculkan notifikasi fallback generik ("JTE Air Quality Index").
    final hasNotificationContent =
        notifTitle.isNotEmpty || notifBody.isNotEmpty;
    final isValidAqiAlert = type == 'aqi_alert' &&
        roomId.isNotEmpty &&
        (roomName.isNotEmpty || aqi.isNotEmpty);

    if (!hasNotificationContent && !isValidAqiAlert) {
      debugPrint('ℹ️ Mengabaikan pesan FCM tanpa konten notifikasi: data=$data');
      return;
    }

    if (roomId.isNotEmpty && !prefService.isRoomVisible(roomId)) {
      return;
    }

    final title = notifTitle.isNotEmpty
        ? notifTitle
        : (roomName.isNotEmpty ? 'Peringatan Udara • $roomName' : 'JTE Air Quality Index');
    final body = notifBody.isNotEmpty
        ? notifBody
        : (aqi.isNotEmpty
            ? 'ISPU $aqi — Periksa kualitas udara ruangan.'
            : 'Periksa kualitas udara ruangan.');

    final notificationId =
        roomId.isNotEmpty ? roomId.hashCode : message.hashCode;

    await _localNotifications.show(
      id: notificationId,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          androidChannelId,
          androidChannelName,
          channelDescription: androidChannelDesc,
          importance: Importance.max,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
          playSound: true,
          styleInformation: BigTextStyleInformation(
            body,
            contentTitle: title,
          ),
        ),
      ),
      payload: jsonEncode(data),
    );
  }

  void _handleMessageOpenedApp(RemoteMessage message) {
    final roomId = message.data['roomId']?.toString();
    if (roomId != null && roomId.isNotEmpty) {
      _openRoomDetail(roomId, fallbackData: message.data);
    }
  }

  /// Dipanggil dari `MyApp` setelah frame pertama siap bila ada navigasi tertunda.
  void consumePendingNavigation() {
    final roomId = _pendingRoomId;
    final fallbackData = _pendingRoomData;
    if (roomId == null || roomId.isEmpty) return;
    _pendingRoomId = null;
    _pendingRoomData = null;
    _openRoomDetail(roomId, fallbackData: fallbackData);
  }

  Room? _findRoomInCache(String roomId) {
    try {
      final cached = StorageService().getJson(_roomsCacheKey);
      if (cached != null && cached['data'] is List) {
        for (final item in (cached['data'] as List)) {
          if (item is Map) {
            final room = Room.fromJson(Map<String, dynamic>.from(item));
            if (room.id == roomId) return room;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  Room _buildFallbackRoom(String roomId, Map<String, dynamic> data) {
    final now = DateTime.now();
    final parsedAqi = double.tryParse(data['aqi']?.toString() ?? '');
    final rawName = data['roomName']?.toString().trim() ?? '';
    return Room(
      id: roomId,
      name: rawName.isNotEmpty ? rawName : 'Detail Ruangan',
      buildingId: '',
      buildingName: data['buildingName']?.toString().trim() ?? '',
      currentAQI: parsedAqi,
      currentData: RoomData(updatedAt: now),
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<Room?> _resolveRoom(
    String roomId, {
    BuildContext? context,
    Map<String, dynamic>? fallbackData,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    // 1. Cek di RoomProvider jika sudah tersedia di memori
    if (context != null) {
      try {
        final roomProvider = Provider.of<RoomProvider>(context, listen: false);
        final inMemory = roomProvider.getRoomById(roomId);
        if (inMemory != null) return inMemory;
      } catch (_) {}
    }

    // 2. Ambil data terbaru langsung dari backend dengan batas waktu singkat
    try {
      return await RoomRepository().getRoomById(roomId).timeout(timeout);
    } catch (e) {
      debugPrint('⚠️ Gagal memuat detail ruangan dari API (fallback ke cache): $e');
    }

    // 3. Fallback ke cache lokal dashboard agar tetap cepat terbuka
    final cached = _findRoomInCache(roomId);
    if (cached != null) return cached;

    // 4. Fallback terakhir dari payload FCM agar tidak pernah stuck
    if (fallbackData != null) {
      return _buildFallbackRoom(roomId, fallbackData);
    }
    return null;
  }

  Future<bool> _isAdminMode(BuildContext context) async {
    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      if (authProvider.isLoggedIn && authProvider.isAdmin) {
        return true;
      }
    } catch (_) {}

    try {
      return await AuthService().hasValidAdminSession();
    } catch (_) {
      return false;
    }
  }

  Future<void> _openRoomDetail(
    String roomId, {
    Map<String, dynamic>? fallbackData,
  }) async {
    final navState = _navigatorKey?.currentState;
    final context = _navigatorKey?.currentContext;
    if (navState == null || context == null) {
      _pendingRoomId = roomId;
      _pendingRoomData = fallbackData;
      return;
    }

    final targetRoom = await _resolveRoom(
      roomId,
      context: context,
      fallbackData: fallbackData,
    );
    if (targetRoom == null) return;

    final currentNavState = _navigatorKey?.currentState;
    final currentContext = _navigatorKey?.currentContext;
    if (currentNavState == null || !currentNavState.mounted) return;

    // Kembalikan stack navigasi ke Dashboard terlebih dahulu agar menekan Back
    // (tombol AppBar maupun navigasi perangkat) selalu menuju Dashboard,
    // bukan halaman sebelum pengguna menekan tombol Home.
    bool hasDashboardInStack = false;
    currentNavState.popUntil((route) {
      final name = route.settings.name;
      if (name == '/dashboard' || name == '/admin-dashboard') {
        hasDashboardInStack = true;
        return true;
      }
      return route.isFirst;
    });

    if (!hasDashboardInStack) {
      final isAdmin = currentContext != null
          ? await _isAdminMode(currentContext)
          : false;
      final freshNavState = _navigatorKey?.currentState;
      if (freshNavState == null || !freshNavState.mounted) return;

      freshNavState.pushNamedAndRemoveUntil(
        isAdmin ? '/admin-dashboard' : '/dashboard',
        (route) => false,
      );
      freshNavState.push(
        MaterialPageRoute(
          builder: (_) => RoomDetailScreen(room: targetRoom),
        ),
      );
      return;
    }

    currentNavState.push(
      MaterialPageRoute(
        builder: (_) => RoomDetailScreen(room: targetRoom),
      ),
    );
  }

  /// Sinkronisasi ulang daftar ruangan terbaru dari `RoomProvider` dengan
  /// topic FCM sesuai visibilitas global admin + preferensi lokal perangkat.
  Future<void> syncRooms(List<Room> rooms) async {
    _knownRooms = List<Room>.from(rooms);
    await syncTopicsFromCurrentState();
  }

  Future<void> syncTopicsFromCurrentState() async {
    if (!_fcmAvailable) return;

    if (_isSyncing) {
      _resyncRequested = true;
      return;
    }

    _isSyncing = true;
    try {
      final prefService = RoomPreferenceService();
      await prefService.init();

      final desiredTopics = <String>{};
      if (prefService.notificationsEnabled) {
        for (final room in _knownRooms) {
          if (room.id.isEmpty) continue;
          if (room.isVisibleOnDashboard && prefService.isRoomVisible(room.id)) {
            desiredTopics.add(sanitizeTopic(room.id));
          }
        }
      } else {
        // Bersihkan notifikasi yang masih tampil di tray saat notifikasi dimatikan
        try {
          await _localNotifications.cancelAll();
        } catch (_) {}
      }

      // Saat notifikasi dimatikan, unsubscribe seluruh gabungan topic tersimpan
      // dan seluruh ruangan yang diketahui agar tidak ada topic yang tertinggal.
      final unsubscribeCandidates = prefService.notificationsEnabled
          ? _subscribedTopics
          : <String>{
              ..._subscribedTopics,
              ..._knownRooms
                  .where((r) => r.id.isNotEmpty)
                  .map((r) => sanitizeTopic(r.id)),
            };

      final toUnsubscribe = unsubscribeCandidates.difference(desiredTopics);
      final toSubscribe = desiredTopics.difference(_subscribedTopics);

      if (toUnsubscribe.isEmpty && toSubscribe.isEmpty) {
        return;
      }

      final messaging = FirebaseMessaging.instance;

      await Future.wait(
        toUnsubscribe.map((topic) async {
          try {
            await messaging.unsubscribeFromTopic(topic);
            _subscribedTopics.remove(topic);
          } catch (e) {
            debugPrint('⚠️ Gagal unsubscribe topic $topic: $e');
          }
        }),
      );

      await Future.wait(
        toSubscribe.map((topic) async {
          try {
            await messaging.subscribeToTopic(topic);
            _subscribedTopics.add(topic);
          } catch (e) {
            debugPrint('⚠️ Gagal subscribe topic $topic: $e');
          }
        }),
      );

      await _saveTopics();
      debugPrint(
        '🔔 FCM topic sync selesai: ${_subscribedTopics.length} ruangan aktif',
      );
    } finally {
      _isSyncing = false;
      if (_resyncRequested) {
        _resyncRequested = false;
        unawaited(syncTopicsFromCurrentState());
      }
    }
  }
}