class AppConstants {
  // API Configuration
  static const String apiBaseUrl = 'https://unila-aqi-lt8b.onrender.com/api'; // For Android emulator
  
  static const String socketUrl = 'https://unila-aqi-lt8b.onrender.com'; // WebSocket URL
  
  // App Information
  static const String appName = 'UNILA Air Quality Index';
  static const String appVersion = '1.0.0';
  static const String appDescription = 'Sistem Monitoring Kualitas Udara UNILA';
  
  // Time Intervals
  static const int autoRefreshInterval = 60; // seconds
  static const int socketReconnectInterval = 5000; // milliseconds
  
  // AQI Thresholds — Permen LHK No. P.14/MENLHK/SETJEN/KUM.1/7/2020
  static const Map<String, dynamic> aqiThresholds = {
    'good': {'min': 0, 'max': 50, 'color': '#28A745'},
    'moderate': {'min': 51, 'max': 100, 'color': '#2196F3'},
    'unhealthy': {'min': 101, 'max': 200, 'color': '#FFC107'},
    'very_unhealthy': {'min': 201, 'max': 300, 'color': '#DC3545'},
    'dangerous': {'min': 301, 'max': 500, 'color': '#37474F'},
  };
  
  // Parameter Ranges — Permen LHK No. P.14/MENLHK/SETJEN/KUM.1/7/2020
  static const Map<String, dynamic> paramRanges = {
    'pm25': {
      'good': {'min': 0, 'max': 15.5},
      'moderate': {'min': 15.6, 'max': 55.4},
      'unhealthy': {'min': 55.5, 'max': 150.4},
      'very_unhealthy': {'min': 150.5, 'max': 250.4},
      'dangerous': {'min': 250.5, 'max': 500},
    },
    'pm10': {
      'good': {'min': 0, 'max': 50},
      'moderate': {'min': 51, 'max': 150},
      'unhealthy': {'min': 151, 'max': 350},
      'very_unhealthy': {'min': 351, 'max': 420},
      'dangerous': {'min': 421, 'max': 500},
    },
    'so2': {
      'good': {'min': 0, 'max': 52},
      'moderate': {'min': 53, 'max': 180},
      'unhealthy': {'min': 181, 'max': 400},
      'very_unhealthy': {'min': 401, 'max': 800},
      'dangerous': {'min': 801, 'max': 1200},
    },
    'co': {
      'good': {'min': 0, 'max': 4000},
      'moderate': {'min': 4001, 'max': 8000},
      'unhealthy': {'min': 8001, 'max': 15000},
      'very_unhealthy': {'min': 15001, 'max': 30000},
      'dangerous': {'min': 30001, 'max': 45000},
    },
    'o3': {
      'good': {'min': 0, 'max': 120},
      'moderate': {'min': 121, 'max': 235},
      'unhealthy': {'min': 236, 'max': 400},
      'very_unhealthy': {'min': 401, 'max': 800},
      'dangerous': {'min': 801, 'max': 1000},
    },
    'no2': {
      'good': {'min': 0, 'max': 80},
      'moderate': {'min': 81, 'max': 200},
      'unhealthy': {'min': 201, 'max': 1130},
      'very_unhealthy': {'min': 1131, 'max': 2260},
      'dangerous': {'min': 2261, 'max': 3000},
    },
    'temperature': {
      'cold': {'max': 20.4},
      'cool_comfortable': {'min': 20.5, 'max': 22.7},
      'optimal': {'min': 22.8, 'max': 25.7},
      'warm_comfortable': {'min': 25.8, 'max': 27.1},
      'hot': {'min': 27.2},
    },
    'humidity': {
      'low': {'max': 39.9},
      'good': {'min': 40, 'max': 60},
      'high': {'min': 60.1},
    },
  };
  
  // Health Recommendations
  static const Map<String, String> healthRecommendations = {
    'good': 'Kualitas udara sangat baik. Dapat beraktivitas seperti biasa.',
    'moderate': 'Kualitas udara cukup baik. Kelompok sensitif mungkin terpengaruh.',
    'unhealthy': 'Kualitas udara tidak sehat. Kelompok sensitif harus mengurangi aktivitas luar.',
    'very_unhealthy': 'Kualitas udara sangat tidak sehat. Semua orang harus mengurangi aktivitas luar.',
    'hazardous': 'Kualitas udara berbahaya. Hindari aktivitas luar ruangan.',
    'dangerous': 'Kualitas udara sangat berbahaya. Tetap di dalam ruangan.',
  };
}