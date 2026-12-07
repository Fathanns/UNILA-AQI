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
import '../../presentation/providers/room_provider.dart';
import 'room_preference_service.dart';

/// Handler pesan FCM ketika aplikasi berada di background atau terminated.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (e) {
    debugPrint('⚠️ Firebase background init error: $e');
  }
}

/// Mengelola Firebase Cloud Messaging (FCM), local heads-up notification,
/// sinkronisasi topic per ruangan (`room_<roomId>`), dan navigasi ke
/// `RoomDetailScreen` saat notifikasi diketuk.
class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  static const String androidChannelId = 'unila_aqi_alerts';
  static const String androidChannelName = 'Peringatan Kualitas Udara';
  static const String androidChannelDesc =
      'Notifikasi saat ISPU ruangan memasuki kategori Tidak Sehat atau lebih tinggi.';
  static const String _subscribedTopicsKey = 'fcm_subscribed_topics';
  static const String _permissionRequestedKey = 'fcm_permission_requested';

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  GlobalKey<NavigatorState>? _navigatorKey;
  bool _initialized = false;
  bool _fcmAvailable = false;
  String? _pendingRoomId;
  List<Room> _knownRooms = <Room>[];
  Set<String> _subscribedTopics = <String>{};

  bool _isSyncing = false;
  bool _resyncRequested = false;

  bool get isAvailable => _fcmAvailable;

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

    // App dibuka dari background dengan mengetuk notifikasi
    FirebaseMessaging.onMessageOpenedApp.listen(_handleMessageOpenedApp);

    // App dibuka dari kondisi terminated dengan mengetuk notifikasi
    final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
    if (initialMessage != null) {
      final roomId = initialMessage.data['roomId']?.toString();
      if (roomId != null && roomId.isNotEmpty) {
        _pendingRoomId = roomId;
      }
    }

    debugPrint('✅ NotificationService (FCM) ready');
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
            final roomId = decoded['roomId']?.toString();
            if (roomId != null && roomId.isNotEmpty) {
              _openRoomDetail(roomId);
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
    final roomId = data['roomId']?.toString() ?? '';
    if (roomId.isNotEmpty && !prefService.isRoomVisible(roomId)) {
      return;
    }

    final title =
        message.notification?.title ?? data['roomName']?.toString() ?? 'UNILA AQI';
    final body = message.notification?.body ??
        (data['aqi'] != null
            ? 'ISPU ${data['aqi']} — Periksa kualitas udara ruangan.'
            : 'Peringatan kualitas udara ruangan.');

    final notificationId =
        roomId.isNotEmpty ? roomId.hashCode : message.hashCode;

    await _localNotifications.show(
      id: notificationId,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          androidChannelId,
          androidChannelName,
          channelDescription: androidChannelDesc,
          importance: Importance.max,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
          playSound: true,
        ),
      ),
      payload: jsonEncode(data),
    );
  }

  void _handleMessageOpenedApp(RemoteMessage message) {
    final roomId = message.data['roomId']?.toString();
    if (roomId != null && roomId.isNotEmpty) {
      _openRoomDetail(roomId);
    }
  }

  /// Dipanggil dari `MyApp` setelah frame pertama siap untuk menangani kasus
  /// app dibuka dari keadaan tertutup (terminated) lewat ketukan notifikasi.
  void consumePendingNavigation() {
    final roomId = _pendingRoomId;
    if (roomId == null || roomId.isEmpty) return;
    _pendingRoomId = null;
    _openRoomDetail(roomId);
  }

  Future<void> _openRoomDetail(String roomId) async {
    final navState = _navigatorKey?.currentState;
    final context = _navigatorKey?.currentContext;
    if (navState == null || context == null) {
      _pendingRoomId = roomId;
      return;
    }

    Room? targetRoom;
    try {
      final roomProvider = Provider.of<RoomProvider>(context, listen: false);
      targetRoom = roomProvider.getRoomById(roomId);
    } catch (_) {}

    if (targetRoom == null) {
      try {
        targetRoom = await RoomRepository().getRoomById(roomId);
      } catch (e) {
        debugPrint('⚠️ Gagal memuat detail ruangan dari notifikasi: $e');
      }
    }

    if (targetRoom == null) return;

    navState.push(
      MaterialPageRoute(
        builder: (_) => RoomDetailScreen(room: targetRoom!),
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
      }

      final toUnsubscribe = _subscribedTopics.difference(desiredTopics);
      final toSubscribe = desiredTopics.difference(_subscribedTopics);

      if (toUnsubscribe.isEmpty && toSubscribe.isEmpty) {
        return;
      }

      final messaging = FirebaseMessaging.instance;

      for (final topic in toUnsubscribe) {
        try {
          await messaging.unsubscribeFromTopic(topic);
          _subscribedTopics.remove(topic);
        } catch (e) {
          debugPrint('⚠️ Gagal unsubscribe topic $topic: $e');
        }
      }

      for (final topic in toSubscribe) {
        try {
          await messaging.subscribeToTopic(topic);
          _subscribedTopics.add(topic);
        } catch (e) {
          debugPrint('⚠️ Gagal subscribe topic $topic: $e');
        }
      }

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