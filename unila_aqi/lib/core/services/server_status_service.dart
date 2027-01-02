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

  // null = belum dicek, true = online, false = offline.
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
    ApiService.onServerStatusHint = (bool online) {
      _setStatus(online);
    };
    ApiService.isServerOfflineHint = () => status.value == false;

    _connectivity.checkConnectivity().then(_handleConnectivityResults);
    _connectivitySub = _connectivity.onConnectivityChanged.listen(
      _handleConnectivityResults,
      onError: (_) {},
    );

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
          // Verifikasi hanya saat sebelumnya online agar tidak looping ketika server mati.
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
      _recoveryRetryTimer?.cancel();
      _setStatus(false);
      return;
    }

    if (wasOffline || status.value != true) {
      checkNow(ignoreThrottle: true).then((online) {
        if (online) {
          _socket.ensureConnected();
        } else {
          // Tunggu sebentar karena DHCP/DNS seluler kadang belum siap sesaat setelah jaringan aktif.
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
      // Paksa reconnect socket hanya saat transisi dari offline ke online.
      if (online && !_socket.isConnected && !_socket.isConnecting) {
        _socket.ensureConnected();
      }
    }
  }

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

  void detach() {
    _activeListeners = (_activeListeners - 1).clamp(0, 1000);
    if (_activeListeners == 0) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<bool> checkNow({bool ignoreThrottle = false}) async {
    if (!_hasNetwork) {
      _setStatus(false);
      return false;
    }

    if (_checking) {
      return status.value ?? false;
    }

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

  bool get isChecking => _checking;

  void dispose() {
    _pollTimer?.cancel();
    _recoveryRetryTimer?.cancel();
    _connectivitySub?.cancel();
    _socketSub?.cancel();
  }
}