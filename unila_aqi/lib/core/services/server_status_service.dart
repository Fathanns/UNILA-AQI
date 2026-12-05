import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'api_service.dart';
import 'socket_service.dart';

class ServerStatusService {
  static final ServerStatusService _instance =
      ServerStatusService._internal();
  factory ServerStatusService() => _instance;

  final ApiService _api = ApiService();
  final SocketService _socket = SocketService();
  final Connectivity _connectivity = Connectivity();

  /// `null` = belum pernah cek, `true` = online, `false` = offline.
  /// Di-notify setiap kali status berubah.
  final ValueNotifier<bool?> status = ValueNotifier<bool?>(null);

  bool _checking = false;
  bool _hasNetwork = true;
  int _activeListeners = 0;
  DateTime? _lastCheckAt;

  Timer? _pollTimer;
  Timer? _recoveryRetryTimer;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  StreamSubscription<bool>? _socketSub;

  ServerStatusService._internal() {
    _initReactiveListeners();
  }

  void _initReactiveListeners() {
    // 1. Sinkronkan instan dengan hasil request HTTP di ApiService
    //    (tanpa memicu checkNow() tambahan saat gagal agar tidak terjadi storm)
    ApiService.onServerStatusHint = (bool online) {
      _setStatus(online);
    };
    ApiService.isServerOfflineHint = () => status.value == false;

    // 2. Pantau perubahan jaringan smartphone secara real-time (Wi-Fi / Seluler)
    _connectivity.checkConnectivity().then(_handleConnectivityResults);
    _connectivitySub = _connectivity.onConnectivityChanged.listen(
      _handleConnectivityResults,
      onError: (_) {},
    );

    // 3. Sinkronkan instan dengan status WebSocket
    if (_socket.isConnected) {
      _setStatus(true);
    }
    _socketSub = _socket.connectionStream.listen((connected) {
      if (connected) {
        _setStatus(true);
      } else {
        if (!_hasNetwork) {
          _setStatus(false);
        } else if (status.value == true) {
          // Hanya verifikasi saat sebelumnya memang online (cegah loop saat server mati)
          checkNow(ignoreThrottle: true);
        }
      }
    });
  }

  void _handleConnectivityResults(List<ConnectivityResult> results) {
    final hasNet = results.any((r) => r != ConnectivityResult.none);
    final wasOffline = !_hasNetwork;
    _hasNetwork = hasNet;

    if (!hasNet) {
      // Internet HP baru saja dimatikan → lampu langsung merah seketika
      _recoveryRetryTimer?.cancel();
      _setStatus(false);
      return;
    }

    // Internet HP baru saja menyala → langsung cek server + sambungkan socket
    if (wasOffline || status.value != true) {
      checkNow(ignoreThrottle: true).then((online) {
        if (online) {
          _socket.ensureConnected();
        } else {
          // DHCP / DNS seluler kadang butuh ~900ms untuk siap setelah aktif
          _recoveryRetryTimer?.cancel();
          _recoveryRetryTimer = Timer(const Duration(milliseconds: 900), () {
            if (_hasNetwork && status.value != true) {
              checkNow(ignoreThrottle: true).then((ok) {
                if (ok) _socket.ensureConnected();
              });
            }
          });
        }
      });
    }
  }

  void _setStatus(bool online) {
    final previous = status.value;
    if (previous != online) {
      status.value = online;
      // Hanya paksa reconnect socket saat transisi baru menjadi online
      if (online && !_socket.isConnected && !_socket.isConnecting) {
        _socket.ensureConnected();
      }
    }
  }

  /// Dipanggil oleh ServerStatusIndicator saat mounted agar polling terpusat
  /// hanya berjalan satu timer untuk seluruh aplikasi.
  void attach({Duration pollInterval = const Duration(seconds: 5)}) {
    _activeListeners++;
    if (_pollTimer == null || !_pollTimer!.isActive) {
      checkNow();
      _pollTimer = Timer.periodic(pollInterval, (_) {
        if (!_hasNetwork) {
          _setStatus(false);
          return;
        }
        checkNow();
      });
    }
  }

  /// Dipanggil oleh ServerStatusIndicator saat dispose.
  void detach() {
    _activeListeners = (_activeListeners - 1).clamp(0, 1000);
    if (_activeListeners == 0) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  /// Lakukan health check segera dengan single-flight + throttle
  /// agar tidak pernah menumpuk request atau menyebabkan frame drop.
  Future<bool> checkNow({bool ignoreThrottle = false}) async {
    if (!_hasNetwork) {
      _setStatus(false);
      return false;
    }

    // Single-flight: jangan pernah tumpuk 2 health check bersamaan
    if (_checking) {
      return status.value ?? false;
    }

    // Throttle ringan (1.5 detik) untuk panggilan otomatis
    final now = DateTime.now();
    if (!ignoreThrottle &&
        _lastCheckAt != null &&
        now.difference(_lastCheckAt!).inMilliseconds < 1500) {
      return status.value ?? false;
    }

    _checking = true;
    _lastCheckAt = now;
    try {
      final online = await _api.checkServerHealth();
      _setStatus(online);
      return online;
    } catch (_) {
      _setStatus(false);
      return false;
    } finally {
      _checking = false;
    }
  }

  /// Dipakai internal untuk testing / logging.
  bool get isChecking => _checking;

  void dispose() {
    _pollTimer?.cancel();
    _recoveryRetryTimer?.cancel();
    _connectivitySub?.cancel();
    _socketSub?.cancel();
  }
}