import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:unila_aqi/presentation/pages/admin/building_management.dart';
import 'package:unila_aqi/presentation/pages/admin/iot_management.dart';
import 'package:unila_aqi/presentation/pages/admin/room_management.dart';
import 'core/themes/app_theme.dart';
import 'data/models/room.dart';
import 'presentation/providers/auth_provider.dart';
import 'presentation/providers/room_provider.dart';
import 'presentation/providers/building_provider.dart';
import 'presentation/pages/auth/mode_selection_screen.dart';
import 'presentation/pages/dashboard/dashboard_screen.dart';
import 'presentation/pages/preferences/room_preferences_screen.dart';
import 'presentation/pages/room/room_detail_screen.dart';
import 'core/services/auth_service.dart';
import 'core/services/storage_service.dart';
import 'core/services/room_preference_service.dart';
import 'core/services/notification_service.dart';
import 'core/services/session_guard_service.dart';
import 'presentation/pages/admin/profile_management.dart';
import 'presentation/pages/admin/admin_management.dart';
import 'presentation/widgets/common/app_snackbar_overlay.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize services
  await StorageService().init();
  await RoomPreferenceService().init();
  await NotificationService().init(
    navigatorKey: SessionGuardService.navigatorKey,
  );
  final initialNotificationRoom = NotificationService().takeInitialRoom();
  final hasValidAdminSession = await AuthService().hasValidAdminSession();
  final hasVisitorSession =
      !hasValidAdminSession && StorageService().isVisitorMode();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => RoomProvider()),
        ChangeNotifierProvider(create: (_) => BuildingProvider()),
      ],
      child: MyApp(
        initialNotificationRoom: initialNotificationRoom,
        hasValidAdminSession: hasValidAdminSession,
        hasVisitorSession: hasVisitorSession,
      ),
    ),
  );
}

class MyApp extends StatelessWidget {
  final Room? initialNotificationRoom;
  final bool hasValidAdminSession;
  final bool hasVisitorSession;

  const MyApp({
    super.key,
    this.initialNotificationRoom,
    this.hasValidAdminSession = false,
    this.hasVisitorSession = false,
  });

  @override
  Widget build(BuildContext context) {
    // Initialize socket connection & auth state when app starts
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      authProvider.initialize();

      final roomProvider = Provider.of<RoomProvider>(context, listen: false);
      // FIXED: catchError agar rejection dari initSocket tidak unhandled.
      roomProvider.initSocket().catchError((e) {
        debugPrint('❌ initSocket error: $e');
      });
      SessionGuardService().startListening();
      NotificationService().consumePendingNavigation();
    });

    final defaultRoute = hasValidAdminSession
        ? '/admin-dashboard'
        : (hasVisitorSession ? '/dashboard' : '/');

    return MaterialApp(
      navigatorKey: SessionGuardService.navigatorKey,
      title: 'JTE Air Quality Index',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      initialRoute: initialNotificationRoom == null
          ? defaultRoute
          : (hasValidAdminSession ? '/admin-dashboard' : '/dashboard'),
      // Selalu bangun initial routes secara eksplisit agar initialRoute
      // '/admin-dashboard' tidak otomatis menumpuk '/' (ModeSelectionScreen) di bawahnya.
      onGenerateInitialRoutes: (_) {
        if (initialNotificationRoom != null) {
          return [
            MaterialPageRoute(
              settings: RouteSettings(
                name: hasValidAdminSession ? '/admin-dashboard' : '/dashboard',
              ),
              builder: (_) =>
                  DashboardScreen(isAdminMode: hasValidAdminSession),
            ),
            MaterialPageRoute(
              builder: (_) =>
                  RoomDetailScreen(room: initialNotificationRoom!),
            ),
          ];
        }

        if (hasValidAdminSession) {
          return [
            MaterialPageRoute(
              settings: const RouteSettings(name: '/admin-dashboard'),
              builder: (_) => const DashboardScreen(isAdminMode: true),
            ),
          ];
        }

        if (hasVisitorSession) {
          return [
            MaterialPageRoute(
              settings: const RouteSettings(name: '/dashboard'),
              builder: (_) => const DashboardScreen(isAdminMode: false),
            ),
          ];
        }

        return [
          MaterialPageRoute(
            settings: const RouteSettings(name: '/'),
            builder: (_) => const ModeSelectionScreen(),
          ),
        ];
      },

      // ✅ Localization: dukung Bahasa Indonesia
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('id', 'ID'), // Bahasa Indonesia
        Locale('en', 'US'), // Fallback (opsional)
      ],
      locale: const Locale('id', 'ID'), // Default seluruh app ke Indonesia

      routes: {
        '/': (context) => const ModeSelectionScreen(),
        '/dashboard': (context) => const DashboardScreen(isAdminMode: false),
        '/admin-dashboard': (context) => const DashboardScreen(isAdminMode: true),
        '/admin/buildings': (context) => const BuildingManagementScreen(),
        '/admin/rooms': (context) => const RoomManagementScreen(),
        '/admin/iot-devices': (context) => const IoTManagementScreen(),
        '/admin/users': (context) => const AdminManagementScreen(),
        '/admin/profile': (context) => const ProfileManagementScreen(),
        '/preferences/rooms': (context) => const RoomPreferencesScreen(),
      },
      // Enable smooth scrolling
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        physics: const BouncingScrollPhysics(),
      ),
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.0),
          ),
          child: AppSnackBarOverlay(
            child: child ?? const SizedBox(),
          ),
        );
      },
    );
  }
}