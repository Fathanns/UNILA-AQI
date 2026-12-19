import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:unila_aqi/data/models/room.dart';
import '../constants/colors.dart';
import '../constants/app_constants.dart';
import '../../presentation/widgets/common/app_snackbar_overlay.dart';

class Helpers {

  // ============================================================
  // ERROR / NETWORK HELPERS
  // ============================================================
  static bool isNetworkError(dynamic error) {
    final s = (error?.toString() ?? '').toLowerCase();
    return s.contains('socketexception') ||
        s.contains('clientexception') ||
        s.contains('handshakeexception') ||
        s.contains('httpexception') ||
        s.contains('http exception') ||
        s.contains('network error') ||
        s.contains('network is unreachable') ||
        s.contains('software caused connection abort') ||
        s.contains('connection terminated') ||
        s.contains('failed host lookup') ||
        s.contains('host lookup') ||
        s.contains('no route to host') ||
        s.contains('connection refused') ||
        s.contains('connection closed') ||
        s.contains('connection reset') ||
        s.contains('connection error') ||
        s.contains('connection failed') ||
        s.contains('xmlhttprequest') ||
        s.contains('timeout') ||
        s.contains('unable to connect') ||
        s.contains('failed to fetch') ||
        s.contains('server unavailable') ||
        s.contains('bad gateway') ||
        s.contains('service unavailable') ||
        s.contains('gateway timeout') ||
        s.contains('<!doctype') ||
        s.contains('<html') ||
        s.contains('(502)') ||
        s.contains('(503)') ||
        s.contains('(504)') ||
        s.contains('(520)') ||
        s.contains('(521)') ||
        s.contains('(522)') ||
        s.contains('(523)') ||
        s.contains('(524)') ||
        s.contains('status 502') ||
        s.contains('status 503') ||
        s.contains('status 504') ||
        s.contains('status 521') ||
        s.contains('status 522') ||
        s.contains('status 523') ||
        s.contains('status 524') ||
        s.contains(': 502') ||
        s.contains(': 503') ||
        s.contains(': 504') ||
        s.contains(': 520') ||
        s.contains(': 521') ||
        s.contains(': 522') ||
        s.contains(': 523') ||
        s.contains(': 524') ||
        s.contains('formatexception') ||
        s.contains('failed to parse response') ||
        s.contains('tidak dapat terhubung ke server');
  }

  static DateTime? _lastServerErrorNotice;
  static DateTime? _lastOfflineCacheNotice;

  static void showServerError(BuildContext context) {
    final now = DateTime.now();
    if (_lastServerErrorNotice != null &&
        now.difference(_lastServerErrorNotice!).inSeconds < 3) {
      return;
    }
    _lastServerErrorNotice = now;
    AppSnackBarOverlay.hide(immediate: true);
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    showSnackBar(
      context,
      'Tidak dapat terhubung ke server. Periksa koneksi internet Anda atau coba beberapa saat lagi.',
      isError: true,
    );
  }

  static void showOfflineCacheNotice(BuildContext context) {
    final now = DateTime.now();
    if (_lastOfflineCacheNotice != null &&
        now.difference(_lastOfflineCacheNotice!).inSeconds < 3) {
      return;
    }
    _lastOfflineCacheNotice = now;
    AppSnackBarOverlay.hide(immediate: true);
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    showSnackBar(
      context,
      'Server tidak dapat dihubungi. Menampilkan data terakhir.',
      isError: true,
    );
  }

  static String friendlyErrorMessage(dynamic error) {
    if (isNetworkError(error)) {
      return 'Tidak dapat terhubung ke server.\nPeriksa koneksi internet Anda atau coba beberapa saat lagi.';
    }
    return 'Terjadi kesalahan saat memuat data.\nSilakan coba lagi.';
  }

  /// Mengekstrak pesan error ramah pengguna (Bahasa Indonesia) dari exception backend.
  /// Error teknis, HTML proxy (502/503/504), FormatException, atau pesan Inggris
  /// otomatis diterjemahkan atau diganti dengan [fallback].
  static String extractBackendMessage(
    dynamic error, {
    required String fallback,
  }) {
    String msg = (error?.toString() ?? '').trim();
    while (msg.startsWith('Exception: ')) {
      msg = msg.substring('Exception: '.length).trim();
    }

    if (msg.isEmpty || isNetworkError(error)) {
      return fallback;
    }

    final lower = msg.toLowerCase();

    // Terjemahkan pesan validasi/autentikasi backend yang masih berbahasa Inggris
    if (lower.contains('invalid credentials')) {
      return 'Username atau password salah.';
    }
    if (lower.contains('account is disabled')) {
      return 'Akun dinonaktifkan.';
    }
    if (lower.contains('invalid or expired token') ||
        lower.contains('invalid token') ||
        lower.contains('no token provided') ||
        lower.contains('unauthorized') ||
        lower.contains('session expired')) {
      return 'Sesi login Anda telah berakhir. Silakan login kembali.';
    }
    if (lower.contains('access denied')) {
      return 'Akses ditolak. Silakan login sebagai admin.';
    }
    if (lower.contains('username already taken')) {
      return 'Username sudah digunakan.';
    }
    if (lower.contains('username is required')) {
      return 'Username wajib diisi.';
    }
    if (lower.contains('invalid email format')) {
      return 'Format email tidak valid.';
    }
    if (lower.contains('old password is incorrect')) {
      return 'Password lama tidak sesuai.';
    }
    if (lower.contains('new password must be different')) {
      return 'Password baru harus berbeda dari password lama.';
    }
    if (lower.contains('password must be at least 8 characters')) {
      return 'Password minimal 8 karakter.';
    }
    if (lower.contains('password must contain both letters and numbers')) {
      return 'Password harus mengandung huruf dan angka.';
    }
    if (lower.contains('room name already exists')) {
      return 'Nama ruangan sudah digunakan di gedung tersebut.';
    }
    if (lower.contains('room not found')) {
      return 'Ruangan tidak ditemukan.';
    }
    if (lower.contains('building not found')) {
      return 'Gedung tidak ditemukan.';
    }
    if (lower.contains('device not found')) {
      return 'Device IoT tidak ditemukan.';
    }
    if (lower.contains('user not found')) {
      return 'Pengguna tidak ditemukan.';
    }

    const noisyTokens = [
      'clientexception',
      'socketexception',
      'handshakeexception',
      'http exception',
      'httpexception',
      'formatexception',
      'unexpected character',
      'unexpected end of input',
      'xmlhttprequest',
      'instance of',
      'failed host lookup',
      'stacktrace',
      'stack trace',
      'mongooseerror',
      'cast to objectid',
      'typeerror',
      'rangeerror',
      'stateerror',
      'nosuchmethoderror',
      'is not a subtype',
      'null check operator',
      'failed to parse response',
      'request failed with status',
      'request failed:',
      'failed to fetch',
      'failed to create',
      'failed to update',
      'failed to delete',
      'failed to load',
      'unsupported http method',
      '<!doctype',
      '<html',
      'bad gateway',
      'service unavailable',
      'gateway timeout',
      'server unavailable',
      'internal server error',
      'server error',
      'error fetching',
      'error creating',
      'error updating',
      'error deleting',
    ];
    final hasNoise = noisyTokens.any(lower.contains);

    if (hasNoise) {
      return fallback;
    }
    return msg;
  }

  // ============================================================
  // AQI HELPERS — Permen LHK No. P.14/MENLHK/SETJEN/KUM.1/7/2020
  // ============================================================
  static Color getAQIColor(double? aqi) {
    if (aqi == null || aqi.isNaN || aqi.isInfinite || aqi < 0) {
      return AppColors.aqiNoData;
    }
    if (aqi <= 50) return AppColors.aqiGood;
    if (aqi <= 100) return AppColors.aqiModerate;
    if (aqi <= 200) return AppColors.aqiUnhealthySensitive;
    if (aqi <= 300) return AppColors.aqiUnhealthy;
    return AppColors.aqiHazardous;
  }

  static String getAQILabel(double? aqi) {
    if (aqi == null || aqi.isNaN || aqi.isInfinite) return 'TIDAK ADA DATA';
    if (aqi < 0) return 'NILAI TIDAK VALID';
    if (aqi <= 50) return 'BAIK';
    if (aqi <= 100) return 'SEDANG';
    if (aqi <= 200) return 'TIDAK SEHAT';
    if (aqi <= 300) return 'SANGAT TIDAK SEHAT';
    return 'BERBAHAYA';
  }

  static String getAQIHealthMessage(double? aqi) {
    if (aqi == null || aqi.isNaN || aqi.isInfinite || aqi < 0) {
      return 'Belum ada data valid dari perangkat.';
    }
    if (aqi <= 50) return AppConstants.healthRecommendations['good']!;
    if (aqi <= 100) return AppConstants.healthRecommendations['moderate']!;
    if (aqi <= 200) return AppConstants.healthRecommendations['unhealthy']!;
    if (aqi <= 300) return AppConstants.healthRecommendations['very_unhealthy']!;
    return AppConstants.healthRecommendations['dangerous']!;
  }

  /// Format nilai AQI ringkas hingga maksimal 2 angka di belakang koma.
  /// Contoh: 50.0 -> "50", 50.10 -> "50.1", 50.13 -> "50.13", null/<0 -> "-".
  static String formatAQI(double? aqi) {
    if (aqi == null || aqi.isNaN || aqi.isInfinite || aqi < 0) return '-';
    final rounded = (aqi * 100).round() / 100;
    if (rounded == rounded.truncateToDouble()) {
      return rounded.toInt().toString();
    }
    return rounded.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }


  // ============================================================
  // ISPU SUB-INDEX & POLUTAN DOMINAN (Permen LHK P.14/2020)
  // ============================================================
  static const List<List<double>> _pm25Breakpoints = [
    [0, 50, 0, 15.5],
    [50, 100, 15.5, 55.4],
    [100, 200, 55.4, 150.4],
    [200, 300, 150.4, 250.4],
    [300, 500, 250.4, 500],
  ];
  static const List<List<double>> _pm10Breakpoints = [
    [0, 50, 0, 50],
    [50, 100, 50, 150],
    [100, 200, 150, 350],
    [200, 300, 350, 420],
    [300, 500, 420, 500],
  ];
  static const List<List<double>> _coBreakpoints = [
    [0, 50, 0, 4000],
    [50, 100, 4000, 8000],
    [100, 200, 8000, 15000],
    [200, 300, 15000, 30000],
    [300, 500, 30000, 45000],
  ];
  static const List<List<double>> _so2Breakpoints = [
    [0, 50, 0, 52],
    [50, 100, 52, 180],
    [100, 200, 180, 400],
    [200, 300, 400, 800],
    [300, 500, 800, 1200],
  ];
  static const List<List<double>> _o3Breakpoints = [
    [0, 50, 0, 120],
    [50, 100, 120, 235],
    [100, 200, 235, 400],
    [200, 300, 400, 800],
    [300, 500, 800, 1000],
  ];
  static const List<List<double>> _no2Breakpoints = [
    [0, 50, 0, 80],
    [50, 100, 80, 200],
    [100, 200, 200, 1130],
    [200, 300, 1130, 2260],
    [300, 500, 2260, 3000],
  ];

  /// Pembulatan standar 2 desimal dengan proteksi batas kategori ISPU.
  /// Selaras dengan `roundISPU` di backend `aqiCalculator.js`.
  static double _roundISPU(double rawIspu, double segmentLowerBound) {
    final clamped = rawIspu.clamp(0.0, 500.0).toDouble();
    double rounded = ((clamped + 1e-12) * 100).round() / 100;
    if (segmentLowerBound > 0 &&
        clamped > segmentLowerBound &&
        rounded <= segmentLowerBound) {
      rounded = double.parse((segmentLowerBound + 0.01).toStringAsFixed(2));
    }
    return rounded;
  }

  static double? _calculateISPUFromConcentration(
    double? concentration,
    List<List<double>> breakpoints,
  ) {
    if (concentration == null ||
        concentration.isNaN ||
        concentration.isInfinite ||
        concentration < 0) {
      return null;
    }

    for (final bp in breakpoints) {
      final ispuLow = bp[0];
      final ispuHigh = bp[1];
      final concLow = bp[2];
      final concHigh = bp[3];

      if (concentration <= concHigh) {
        if (concentration == concLow) return ispuLow;
        if (concentration == concHigh) return ispuHigh;
        final concRange = concHigh - concLow;
        if (concRange == 0) return ispuHigh;
        final ispu =
            ((ispuHigh - ispuLow) / concRange) * (concentration - concLow) +
                ispuLow;
        return _roundISPU(ispu, ispuLow);
      }
    }
    return 500.0;
  }

  static double? calculateISPUFromPM25(double? v) =>
      _calculateISPUFromConcentration(v, _pm25Breakpoints);
  static double? calculateISPUFromPM10(double? v) =>
      _calculateISPUFromConcentration(v, _pm10Breakpoints);
  static double? calculateISPUFromCO(double? v) =>
      _calculateISPUFromConcentration(v, _coBreakpoints);
  static double? calculateISPUFromSO2(double? v) =>
      _calculateISPUFromConcentration(v, _so2Breakpoints);
  static double? calculateISPUFromO3(double? v) =>
      _calculateISPUFromConcentration(v, _o3Breakpoints);
  static double? calculateISPUFromNO2(double? v) =>
      _calculateISPUFromConcentration(v, _no2Breakpoints);

  /// Menentukan polutan dominan penentu ISPU dari 6 parameter polutan yang valid (>= 0).
  /// Selaras dengan `aqiCalculator.js` (tie-breaker: CO -> SO2 -> O3 -> NO2 -> PM2.5 -> PM10).
  /// Mengembalikan salah satu: `'pm25'`, `'pm10'`, `'co'`, `'so2'`, `'o3'`, `'no2'`, atau `null`.
  static String? getDominantPollutant(RoomData data) {
    final candidates = <MapEntry<String, double>>[];

    final ispuCO = calculateISPUFromCO(data.co);
    if (ispuCO != null) candidates.add(MapEntry('co', ispuCO));

    final ispuSO2 = calculateISPUFromSO2(data.so2);
    if (ispuSO2 != null) candidates.add(MapEntry('so2', ispuSO2));

    final ispuO3 = calculateISPUFromO3(data.o3);
    if (ispuO3 != null) candidates.add(MapEntry('o3', ispuO3));

    final ispuNO2 = calculateISPUFromNO2(data.no2);
    if (ispuNO2 != null) candidates.add(MapEntry('no2', ispuNO2));

    final ispuPM25 = calculateISPUFromPM25(data.pm25);
    if (ispuPM25 != null) candidates.add(MapEntry('pm25', ispuPM25));

    final ispuPM10 = calculateISPUFromPM10(data.pm10);
    if (ispuPM10 != null) candidates.add(MapEntry('pm10', ispuPM10));

    if (candidates.isEmpty) return null;

    var dominant = candidates.first;
    for (final entry in candidates.skip(1)) {
      if (entry.value > dominant.value) {
        dominant = entry;
      }
    }
    return dominant.key;
  }

  /// Format nilai sensor persis seperti yang diterima tanpa pembulatan.
  /// Angka bulat (mis. 45.0) ditampilkan tanpa ".0" ("45"),
  /// sedangkan angka desimal (mis. 18.34) ditampilkan utuh ("18.34").
  /// Nilai null atau negatif (< 0) ditampilkan sebagai "-".
  static String formatSensorValue(double? value) {
    if (value == null || value.isNaN || value.isInfinite || value < 0) {
      return '-';
    }
    if (value == value.truncateToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  // PM2.5 (Permen LHK P.14/2020)
  static String getPM25Status(double? v) {
    if (v == null || v.isNaN || v.isInfinite) return 'DATA TIDAK DITERIMA';
    if (v < 0) return 'NILAI TIDAK VALID';
    if (v <= 15.5) return 'BAIK';
    if (v <= 55.4) return 'SEDANG';
    if (v <= 150.4) return 'TIDAK SEHAT';
    if (v <= 250.4) return 'SANGAT TIDAK SEHAT';
    return 'BERBAHAYA';
  }
  static Color getPM25Color(double? v) {
    if (v == null || v.isNaN || v.isInfinite || v < 0) return AppColors.aqiNoData;
    if (v <= 15.5) return AppColors.aqiGood;
    if (v <= 55.4) return AppColors.aqiModerate;
    if (v <= 150.4) return AppColors.aqiUnhealthySensitive;
    if (v <= 250.4) return AppColors.aqiUnhealthy;
    return AppColors.aqiHazardous;
  }

  // PM10
  static String getPM10Status(double? v) {
    if (v == null || v.isNaN || v.isInfinite) return 'DATA TIDAK DITERIMA';
    if (v < 0) return 'NILAI TIDAK VALID';
    if (v <= 50) return 'BAIK';
    if (v <= 150) return 'SEDANG';
    if (v <= 350) return 'TIDAK SEHAT';
    if (v <= 420) return 'SANGAT TIDAK SEHAT';
    return 'BERBAHAYA';
  }
  static Color getPM10Color(double? v) {
    if (v == null || v.isNaN || v.isInfinite || v < 0) return AppColors.aqiNoData;
    if (v <= 50) return AppColors.aqiGood;
    if (v <= 150) return AppColors.aqiModerate;
    if (v <= 350) return AppColors.aqiUnhealthySensitive;
    if (v <= 420) return AppColors.aqiUnhealthy;
    return AppColors.aqiHazardous;
  }

  // CO
  static String getCOStatus(double? v) {
    if (v == null || v.isNaN || v.isInfinite) return 'DATA TIDAK DITERIMA';
    if (v < 0) return 'NILAI TIDAK VALID';
    if (v <= 4000) return 'BAIK';
    if (v <= 8000) return 'SEDANG';
    if (v <= 15000) return 'TIDAK SEHAT';
    if (v <= 30000) return 'SANGAT TIDAK SEHAT';
    return 'BERBAHAYA';
  }
  static Color getCOColor(double? v) {
    if (v == null || v.isNaN || v.isInfinite || v < 0) return AppColors.aqiNoData;
    if (v <= 4000) return AppColors.aqiGood;
    if (v <= 8000) return AppColors.aqiModerate;
    if (v <= 15000) return AppColors.aqiUnhealthySensitive;
    if (v <= 30000) return AppColors.aqiUnhealthy;
    return AppColors.aqiHazardous;
  }

  // SO2 (Permen LHK P.14/2020)
  static String getSO2Status(double? v) {
    if (v == null || v.isNaN || v.isInfinite) return 'DATA TIDAK DITERIMA';
    if (v < 0) return 'NILAI TIDAK VALID';
    if (v <= 52) return 'BAIK';
    if (v <= 180) return 'SEDANG';
    if (v <= 400) return 'TIDAK SEHAT';
    if (v <= 800) return 'SANGAT TIDAK SEHAT';
    return 'BERBAHAYA';
  }
  static Color getSO2Color(double? v) {
    if (v == null || v.isNaN || v.isInfinite || v < 0) return AppColors.aqiNoData;
    if (v <= 52) return AppColors.aqiGood;
    if (v <= 180) return AppColors.aqiModerate;
    if (v <= 400) return AppColors.aqiUnhealthySensitive;
    if (v <= 800) return AppColors.aqiUnhealthy;
    return AppColors.aqiHazardous;
  }

  // O3
  static String getO3Status(double? v) {
    if (v == null || v.isNaN || v.isInfinite) return 'DATA TIDAK DITERIMA';
    if (v < 0) return 'NILAI TIDAK VALID';
    if (v <= 120) return 'BAIK';
    if (v <= 235) return 'SEDANG';
    if (v <= 400) return 'TIDAK SEHAT';
    if (v <= 800) return 'SANGAT TIDAK SEHAT';
    return 'BERBAHAYA';
  }
  static Color getO3Color(double? v) {
    if (v == null || v.isNaN || v.isInfinite || v < 0) return AppColors.aqiNoData;
    if (v <= 120) return AppColors.aqiGood;
    if (v <= 235) return AppColors.aqiModerate;
    if (v <= 400) return AppColors.aqiUnhealthySensitive;
    if (v <= 800) return AppColors.aqiUnhealthy;
    return AppColors.aqiHazardous;
  }

  // NO2
  static String getNO2Status(double? v) {
    if (v == null || v.isNaN || v.isInfinite) return 'DATA TIDAK DITERIMA';
    if (v < 0) return 'NILAI TIDAK VALID';
    if (v <= 80) return 'BAIK';
    if (v <= 200) return 'SEDANG';
    if (v <= 1130) return 'TIDAK SEHAT';
    if (v <= 2260) return 'SANGAT TIDAK SEHAT';
    return 'BERBAHAYA';
  }
  static Color getNO2Color(double? v) {
    if (v == null || v.isNaN || v.isInfinite || v < 0) return AppColors.aqiNoData;
    if (v <= 80) return AppColors.aqiGood;
    if (v <= 200) return AppColors.aqiModerate;
    if (v <= 1130) return AppColors.aqiUnhealthySensitive;
    if (v <= 2260) return AppColors.aqiUnhealthy;
    return AppColors.aqiHazardous;
  }

  // Temperature
  static String getTemperatureStatus(double? v) {
    if (v == null || v.isNaN || v.isInfinite) return 'DATA TIDAK DITERIMA';
    if (v < 0) return 'NILAI TIDAK VALID';
    if (v < 20.5) return 'DINGIN';
    if (v < 22.8) return 'SEJUK NYAMAN';
    if (v < 25.8) return 'NYAMAN OPTIMAL';
    if (v <= 27.1) return 'HANGAT NYAMAN';
    return 'PANAS';
  }

  static Color getTemperatureColor(double? v) {
    if (v == null || v.isNaN || v.isInfinite || v < 0) return AppColors.aqiNoData;
    if (v < 20.5) return AppColors.aqiUnhealthy;
    if (v < 22.8) return AppColors.warning;
    if (v < 25.8) return AppColors.aqiGood;
    if (v <= 27.1) return AppColors.warning;
    return AppColors.aqiUnhealthy;
  }

  // Humidity
  static String getHumidityStatus(double? v) {
    if (v == null || v.isNaN || v.isInfinite) return 'DATA TIDAK DITERIMA';
    if (v < 0) return 'NILAI TIDAK VALID';
    if (v < 40) return 'KURANG LEMBAB';
    if (v <= 60) return 'BAIK';
    return 'LEMBAB';
  }

  static Color getHumidityColor(double? v) {
    if (v == null || v.isNaN || v.isInfinite || v < 0) return AppColors.aqiNoData;
    if (v < 40) return AppColors.aqiUnhealthy;
    if (v <= 60) return AppColors.aqiGood;
    return AppColors.aqiUnhealthy;
  }

  /// Warna kategori berdasarkan rentang batas masing-masing parameter
  /// (sinkron dengan Room Card & kartu parameter di Room Detail).
  static Color getParameterValueColor(String parameter, double? value) {
    switch (parameter) {
      case 'aqi':
        return getAQIColor(value);
      case 'pm25':
        return getPM25Color(value);
      case 'pm10':
        return getPM10Color(value);
      case 'co':
        return getCOColor(value);
      case 'so2':
        return getSO2Color(value);
      case 'o3':
        return getO3Color(value);
      case 'no2':
        return getNO2Color(value);
      case 'temperature':
        return getTemperatureColor(value);
      case 'humidity':
        return getHumidityColor(value);
      default:
        return AppColors.aqiNoData;
    }
  }

  // ============================================================
  // DATE & TIME HELPERS
  // ============================================================
  static String formatDateTime(DateTime dateTime, {String format = 'dd/MM/yyyy HH:mm'}) {
    return DateFormat(format).format(dateTime);
  }

  static String formatLastUpdate(DateTime dateTime) {
    final localTime = dateTime.toLocal();
    final now = DateTime.now().toLocal();

    if (localTime.year == now.year &&
        localTime.month == now.month &&
        localTime.day == now.day) {
      return '  ${_formatLocalTime(localTime)}';
    }

    final yesterday = DateTime(now.year, now.month, now.day - 1);
    if (localTime.year == yesterday.year &&
        localTime.month == yesterday.month &&
        localTime.day == yesterday.day) {
      return 'Kemarin ${_formatLocalTime(localTime)}';
    }

    return DateFormat('dd/MM HH:mm').format(localTime);
  }

  static String formatLastUpdateWithDate(DateTime dateTime) {
    final localTime = dateTime.toLocal();
    final now = DateTime.now().toLocal();

    if (localTime.year == now.year &&
        localTime.month == now.month &&
        localTime.day == now.day) {
      return 'Hari ini ${_formatLocalTime(localTime)}';
    }

    final yesterday = DateTime(now.year, now.month, now.day - 1);
    if (localTime.year == yesterday.year &&
        localTime.month == yesterday.month &&
        localTime.day == yesterday.day) {
      return 'Kemarin ${_formatLocalTime(localTime)}';
    }

    return DateFormat('dd/MM HH:mm').format(localTime);
  }

  static String _formatLocalTime(DateTime localTime) {
    final hour = localTime.hour.toString().padLeft(2, '0');
    final minute = localTime.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  static String formatLocalTimeForDisplay(DateTime dateTime) {
    final localTime = dateTime.toLocal();
    return DateFormat.Hm().format(localTime);
  }

  static String formatLocalTimeWithAmPm(DateTime dateTime) {
    final localTime = dateTime.toLocal();
    return DateFormat('hh:mm a').format(localTime);
  }

  static String formatLocalDateTimeFull(DateTime dateTime) {
    final localTime = dateTime.toLocal();
    return DateFormat('dd MMM yyyy HH:mm').format(localTime);
  }

  static String formatRealTimeUpdate(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inSeconds < 10) {
      return 'Live • Baru saja';
    } else if (difference.inSeconds < 60) {
      return 'Live • ${difference.inSeconds} detik lalu';
    } else if (difference.inMinutes < 5) {
      return 'Live • ${difference.inMinutes} menit lalu';
    } else {
      return 'Terakhir update ${DateFormat('HH:mm').format(dateTime)}';
    }
  }

  static Map<String, dynamic> formatUpdateWithStatus(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    String text;
    Color color;
    IconData icon;

    if (difference.inSeconds < 30) {
      text = 'Live • ${DateFormat('HH:mm').format(dateTime)}';
      color = Colors.green;
      icon = Icons.circle;
    } else if (difference.inSeconds < 60) {
      text = 'Baru • ${DateFormat('HH:mm').format(dateTime)}';
      color = Colors.green;
      icon = Icons.circle;
    } else if (difference.inMinutes < 5) {
      text = 'Terakhir update ${DateFormat('HH:mm').format(dateTime)}';
      color = Colors.blue;
      icon = Icons.circle;
    } else if (difference.inMinutes < 15) {
      text = 'Terakhir update ${DateFormat('HH:mm').format(dateTime)}';
      color = Colors.orange;
      icon = Icons.circle;
    } else {
      text = 'Update lama • ${DateFormat('dd/MM HH:mm').format(dateTime)}';
      color = Colors.grey;
      icon = Icons.circle;
    }

    return {
      'text': text,
      'color': color,
      'icon': icon,
      'isRecent': difference.inMinutes < 5,
      'difference': difference
    };
  }

  static String formatTimeAgo(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inSeconds < 60) {
      return '${difference.inSeconds} detik lalu';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes} menit lalu';
    } else if (difference.inHours < 24) {
      return '${difference.inHours} jam lalu';
    } else if (difference.inDays < 7) {
      return '${difference.inDays} hari lalu';
    } else {
      return DateFormat('dd MMM yyyy').format(dateTime);
    }
  }

  static Map<String, String> formatCompactLastUpdate(DateTime dateTime) {
    final localTime = dateTime.toLocal();
    final now = DateTime.now().toLocal();
    final timeStr = _formatLocalTime(localTime);

    if (localTime.year == now.year &&
        localTime.month == now.month &&
        localTime.day == now.day) {
      return {'label': 'HARI INI', 'time': timeStr};
    }

    final yesterday = DateTime(now.year, now.month, now.day - 1);
    if (localTime.year == yesterday.year &&
        localTime.month == yesterday.month &&
        localTime.day == yesterday.day) {
      return {'label': 'KEMARIN', 'time': timeStr};
    }

    return {
      'label': DateFormat('dd/MM').format(localTime),
      'time': timeStr,
    };
  }

  // ============================================================
  // UI HELPERS
  // ============================================================
  static String? _lastSnackMessage;
  static bool? _lastSnackIsError;
  static DateTime? _lastSnackTime;
  static const Duration _snackDuration = Duration(milliseconds: 2500);

  /// Menampilkan SnackBar tanpa menumpuk antrean (anti-spam):
  /// - Jika pesan identik baru saja tampil (< 2.5 detik, mis. hapus banyak item cepat),
  ///   abaikan duplikatnya agar tidak spam atau berkedip berulang.
  /// - Jika pesan berbeda (mis. habis hapus cepat lalu langsung edit), langsung
  ///   bersihkan SnackBar lama dan tampilkan pesan baru seketika.
  static void showSnackBar(BuildContext context, String message, {bool isError = false}) {
    final now = DateTime.now();
    final isSameRecentMessage = _lastSnackMessage == message &&
        _lastSnackIsError == isError &&
        _lastSnackTime != null &&
        now.difference(_lastSnackTime!) < _snackDuration;

    if (isSameRecentMessage) {
      return;
    }

    _lastSnackMessage = message;
    _lastSnackIsError = isError;
    _lastSnackTime = now;

    final bgColor = isError ? AppColors.error : AppColors.success;

    // Utamakan global overlay di atas Navigator agar SnackBar tidak tertutup Drawer.
    final shownInOverlay = AppSnackBarOverlay.show(
      message: message,
      backgroundColor: bgColor,
      duration: _snackDuration,
    );
    if (shownInOverlay) {
      return;
    }

    // Fallback jika AppSnackBarOverlay belum terpasang (mis. saat widget test terisolasi).
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: bgColor,
        behavior: SnackBarBehavior.floating,
        duration: _snackDuration,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  static void showLoadingDialog(BuildContext context, {String message = 'Memuat...'}) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Text(message),
          ],
        ),
      ),
    );
  }

  static void dismissLoadingDialog(BuildContext context) {
    Navigator.of(context, rootNavigator: true).pop();
  }

  // ============================================================
  // VALIDATION HELPERS
  // ============================================================
  static bool isValidEmail(String email) {
    final emailRegex = RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$');
    return emailRegex.hasMatch(email);
  }

  static bool isValidPassword(String password) {
    return password.length >= 8;
  }

  // ============================================================
  // STRING HELPERS
  // ============================================================
  static String capitalize(String text) {
    if (text.isEmpty) return text;
    return text[0].toUpperCase() + text.substring(1).toLowerCase();
  }

  static String truncateWithEllipsis(String text, int maxLength) {
    if (text.length <= maxLength) return text;
    return '${text.substring(0, maxLength)}...';
  }

  // ============================================================
  // JSON HELPERS
  // ============================================================
  static Map<String, dynamic> safeJsonDecode(String jsonString) {
    try {
      return jsonDecode(jsonString);
    } catch (e) {
      return {};
    }
  }

  static String safeJsonEncode(Map<String, dynamic> data) {
    try {
      return jsonEncode(data);
    } catch (e) {
      return '{}';
    }
  }

  // ============================================================
  // NETWORK / COLOR HELPERS
  // ============================================================
  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1048576) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1048576).toStringAsFixed(1)} MB';
  }

  static Color hexToColor(String hexString) {
    final buffer = StringBuffer();
    if (hexString.length == 6 || hexString.length == 7) buffer.write('ff');
    buffer.write(hexString.replaceFirst('#', ''));
    return Color(int.parse(buffer.toString(), radix: 16));
  }

  static String colorToHex(Color color) {
    return '#${color.value.toRadixString(16).padLeft(8, '0').substring(2)}';
  }

  static List<String> getDetailedRecommendations(Room room) {
    final recommendations = <String>[];
    final data = room.currentData;
    final aqi = room.currentAQI;

    // 0. NO DATA
    if (aqi == null || aqi.isNaN || aqi.isInfinite || aqi < 0) {
      recommendations.add('BELUM ADA DATA');
      recommendations.add(
          'Perangkat belum mengirimkan data yang valid. Data akan muncul setelah polling berhasil.');
      recommendations.add(
          'Jika kondisi ini berlangsung lama, hubungi admin untuk memeriksa perangkat.');
      return recommendations;
    }

    // 1. AQI
    // if (aqi <= 50) {
    //   recommendations.add(
    //       'ISPU: Aman untuk perkuliahan normal dengan durasi berapa pun. Tidak perlu tindakan khusus.');
    // } else if (aqi <= 100) {
    //   recommendations.add(
    //       'ISPU: Perkuliahan tatap muka tetap aman. Pastikan ruangan bebas debu berlebih. Kelompok sensitif sebaiknya tidak duduk dekat jendela/sumber polusi.');
    // } else if (aqi <= 200) {
    //   recommendations.add(
    //       'ISPU: Kurangi aktivitas fisik berat di ruangan. Nyalakan air purifier bila tersedia. Pertimbangkan memindahkan kelas ke ruangan dengan ventilasi lebih baik.');
    // } else if (aqi <= 300) {
    //   recommendations.add(
    //       'ISPU: Wajib memakai masker di dalam ruangan. Nyalakan air purifier kecepatan maksimum. Batasi durasi tatap muka.');
    // } else {
    //   recommendations.add(
    //       'ISPU: Tidak ada aktivitas akademik tatap muka. Alihkan seluruhnya ke daring.');
    // }

    // 2. PM2.5 (Permen LHK P.14/2020)
    final pm25 = data.pm25;
    if (pm25 != null) {
      if (pm25 < 0) {
        recommendations.add(
            'PM2.5: Nilai tidak valid. Periksa kondisi atau kalibrasi sensor.');
      } else if (pm25 <= 15.5) {
        recommendations.add(
            'PM2.5: Aman untuk aktivitas perkuliahan normal. Tetap jaga kebersihan lantai dan meja.');
      } else if (pm25 <= 55.4) {
        recommendations.add(
            'PM2.5: Aktifkan air purifier bila tersedia dan hindari aktivitas yang menimbulkan debu.');
      } else if (pm25 <= 150.4) {
        recommendations.add(
            'PM2.5: Nyalakan air purifier dan disarankan mengenakan masker selama berada di ruangan.');
      } else if (pm25 <= 250.4) {
        recommendations.add(
            'PM2.5: Gunakan masker selama di dalam ruangan dan atur air purifier pada kecepatan maksimum.');
      } else {
        recommendations.add(
            'PM2.5: Hentikan aktivitas tatap muka dan segera evakuasi ruangan bila diperlukan.');
      }
    }

    // 3. PM10
    final pm10 = data.pm10;
    if (pm10 != null) {
      if (pm10 < 0) {
        recommendations.add(
            'PM10: Nilai tidak valid. Periksa kondisi atau kalibrasi sensor.');
      } else if (pm10 <= 50) {
        recommendations.add(
            'PM10: Aman untuk aktivitas perkuliahan normal. Tetap jaga kebersihan lantai dan meja.');
      } else if (pm10 <= 150) {
        recommendations.add(
            'PM10: Bersihkan ruangan dengan metode basah (pel basah) sebelum perkuliahan dimulai.');
      } else if (pm10 <= 350) {
        recommendations.add(
            'PM10: Aktifkan air purifier dan disarankan mengenakan masker selama berada di ruangan.');
      } else if (pm10 <= 420) {
        recommendations.add(
            'PM10: Gunakan masker, atur air purifier pada kecepatan maksimum, dan batasi aktivitas fisik di dalam ruangan.');
      } else {
        recommendations.add(
            'PM10: Hentikan aktivitas tatap muka, segera evakuasi ruangan, dan periksa sumber debu.');
      }
    }

    // 4. CO
    final co = data.co;
    if (co != null) {
      if (co < 0) {
        recommendations.add(
            'CO: Nilai tidak valid. Periksa kondisi atau kalibrasi sensor.');
      } else if (co <= 4000) {
        recommendations.add('CO: Aman untuk aktivitas perkuliahan normal.');
      } else if (co <= 8000) {
        recommendations.add(
            'CO: Pastikan ventilasi mekanis dan sirkulasi udara segar AC berfungsi dengan baik.');
      } else if (co <= 15000) {
        recommendations.add(
            'CO: Buka jendela dan pintu untuk ventilasi silang, lalu nyalakan exhaust fan.');
      } else if (co <= 30000) {
        recommendations.add(
            'CO: Lakukan ventilasi darurat dengan membuka seluruh akses udara dan menyalakan exhaust fan pada kecepatan maksimum.');
      } else {
        recommendations.add(
            'CO: Segera evakuasi ruangan dan periksa sistem HVAC atau potensi kebocoran gas.');
      }
    }

    // 5. SO2 (Permen LHK P.14/2020)
    final so2 = data.so2;
    if (so2 != null) {
      if (so2 < 0) {
        recommendations.add(
            'SO2: Nilai tidak valid. Periksa kondisi atau kalibrasi sensor.');
      } else if (so2 <= 52) {
        recommendations.add('SO2: Aman untuk aktivitas perkuliahan normal.');
      } else if (so2 <= 180) {
        recommendations.add(
            'SO2: Pastikan ventilasi ruangan berjalan baik dan hindari sumber pembakaran di sekitar ruangan.');
      } else if (so2 <= 400) {
        recommendations.add(
            'SO2: Aktifkan ventilasi atau exhaust fan, kurangi aktivitas fisik berat, dan disarankan mengenakan masker.');
      } else if (so2 <= 800) {
        recommendations.add(
            'SO2: Gunakan masker, maksimalkan ventilasi ruangan, dan pertimbangkan memindahkan kelas atau mengalihkannya ke daring.');
      } else {
        recommendations.add(
            'SO2: Segera evakuasi ruangan dan lakukan pemeriksaan terhadap sumber gas sulfur.');
      }
    }

    // 6. NO2
    final no2 = data.no2;
    if (no2 != null) {
      if (no2 < 0) {
        recommendations.add(
            'NO2: Nilai tidak valid. Periksa kondisi atau kalibrasi sensor.');
      } else if (no2 <= 80) {
        recommendations.add('NO2: Aman untuk aktivitas perkuliahan normal.');
      } else if (no2 <= 200) {
        recommendations.add(
            'NO2: Pastikan sirkulasi udara ruangan baik dan hindari sumber pembakaran di dalam ruangan.');
      } else if (no2 <= 1130) {
        recommendations.add(
            'NO2: Nyalakan ventilasi atau exhaust fan, kurangi kepadatan penghuni ruangan, dan disarankan mengenakan masker.');
      } else if (no2 <= 2260) {
        recommendations.add(
            'NO2: Gunakan masker, lakukan ventilasi darurat, dan pertimbangkan mengosongkan ruangan sementara.');
      } else {
        recommendations.add(
            'NO2: Segera evakuasi ruangan dan periksa sistem HVAC atau potensi kebocoran gas.');
      }
    }

    // 7. O3
    final o3 = data.o3;
    if (o3 != null) {
      if (o3 < 0) {
        recommendations.add(
            'O3: Nilai tidak valid. Periksa kondisi atau kalibrasi sensor.');
      } else if (o3 <= 120) {
        recommendations.add('O3: Aman untuk aktivitas perkuliahan normal.');
      } else if (o3 <= 235) {
        recommendations.add(
            'O3: Kelompok sensitif disarankan mengurangi aktivitas fisik berat di dalam ruangan.');
      } else if (o3 <= 400) {
        recommendations.add(
            'O3: Kurangi aktivitas fisik berat, aktifkan air purifier bila tersedia, dan disarankan mengenakan masker.');
      } else if (o3 <= 800) {
        recommendations.add(
            'O3: Gunakan masker, batasi durasi perkuliahan tatap muka, dan pertimbangkan pengalihan ke daring.');
      } else {
        recommendations.add(
            'O3: Hentikan aktivitas tatap muka, segera evakuasi ruangan, dan periksa sumber ozon.');
      }
    }

    // 8. Suhu
    final temp = data.temperature;
    if (temp != null) {
      if (temp < 0) {
        recommendations.add(
            'Suhu: Nilai tidak valid. Periksa kondisi atau kalibrasi sensor.');
      } else if (temp < 20.5) {
        recommendations.add(
            'Suhu: Terlalu dingin. Naikkan suhu AC atau matikan sementara, dan gunakan pakaian hangat.');
      } else if (temp < 22.8) {
        recommendations.add(
            'Suhu: Sejuk nyaman. Aktivitas belajar tetap aman, sesuaikan suhu AC bila terasa terlalu sejuk.');
      } else if (temp < 25.8) {
        recommendations.add(
            'Suhu: Nyaman optimal untuk belajar dan beraktivitas. Tidak perlu tindakan.');
      } else if (temp <= 27.1) {
        recommendations.add(
            'Suhu: Hangat nyaman. Pastikan sirkulasi udara baik atau nyalakan AC/kipas secukupnya.');
      } else {
        recommendations.add(
            'Suhu: Terlalu panas. Nyalakan AC/kipas, buka ventilasi bila AC tidak tersedia, dan sediakan air minum.');
      }
    }

    // 9. Kelembaban
    final humidity = data.humidity;
    if (humidity != null) {
      if (humidity < 0) {
        recommendations.add(
            'Kelembaban: Nilai tidak valid. Periksa kondisi atau kalibrasi sensor.');
      } else if (humidity < 40) {
        recommendations.add(
            'Kelembaban: Udara terlalu kering (kurang lembab). Gunakan humidifier, hindari AC terlalu dingin, dan perbanyak minum air.');
      } else if (humidity <= 60) {
        recommendations.add(
            'Kelembaban: Kondisi baik dan optimal. Tidak perlu tindakan.');
      } else {
        recommendations.add(
            'Kelembaban: Udara terlalu lembab. Nyalakan dehumidifier atau AC mode dry dan tingkatkan ventilasi untuk mencegah jamur.');
      }
    }

    return recommendations;
  }
}
