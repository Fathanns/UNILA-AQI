class Room {
  final String id;
  final String name;
  final String buildingId;
  final String buildingName;
  final String? iotDeviceId;
  /// Nama device IoT yang dikaitkan (diresolve backend dari `iotDeviceId`).
  /// `null` = belum ada device / cache lama tanpa field ini.
  final String? iotDeviceName;
  /// Kontrol visibilitas global oleh admin (default `true`).
  final bool isVisibleOnDashboard;
  final double? currentAQI; // ✅ nullable — null = no_data, mendukung desimal
  final RoomData currentData;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? createdBy;
  final bool hasBeenEdited;
  final DateTime? lastEditedAt;
  final String? lastEditedBy;

  Room({
    required this.id,
    required this.name,
    required this.buildingId,
    required this.buildingName,
    this.iotDeviceId,
    this.iotDeviceName,
    this.isVisibleOnDashboard = true,
    this.currentAQI,
    required this.currentData,
    required this.createdAt,
    required this.updatedAt,
    this.createdBy,
    this.hasBeenEdited = false,
    this.lastEditedAt,
    this.lastEditedBy,
  });

  factory Room.fromJson(Map<String, dynamic> json) {
    final createdAt = DateTime.parse(json['createdAt']);
    final lastEditedAt = json['lastEditedAt'] != null
        ? DateTime.tryParse(json['lastEditedAt'].toString())
        : null;
    final lastEditedBy = json['lastEditedBy'] is Map
        ? json['lastEditedBy']['username']?.toString()
        : json['lastEditedBy']?.toString();
    final createdBy = json['createdBy'] is Map
        ? json['createdBy']['username']?.toString()
        : json['createdBy']?.toString();
    final hasBeenEdited = json['hasBeenEdited'] is bool
        ? json['hasBeenEdited'] as bool
        : (lastEditedAt != null &&
            lastEditedAt.difference(createdAt).inSeconds.abs() > 2);

    return Room(
      id: json['_id'] ?? json['id'],
      name: json['name'],
      buildingId: json['building'] is String
          ? json['building']
          : json['building']['_id'] ?? json['building']['id'],
      buildingName: json['buildingName'] ??
          (json['building'] is Map ? json['building']['name'] : 'Unknown'),
      iotDeviceId: json['iotDeviceId'],
      iotDeviceName: json['iotDeviceName']?.toString(),
      isVisibleOnDashboard: json['isVisibleOnDashboard'] is bool
          ? json['isVisibleOnDashboard'] as bool
          : true,
      currentAQI: json['currentAQI'] == null
          ? null
          : (json['currentAQI'] as num).toDouble(),
      currentData: RoomData.fromJson(json['currentData'] ?? {}),
      createdAt: createdAt,
      updatedAt: DateTime.parse(json['updatedAt']),
      createdBy: createdBy,
      hasBeenEdited: hasBeenEdited,
      lastEditedAt: lastEditedAt,
      lastEditedBy: lastEditedBy,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'building': buildingId,
      'buildingName': buildingName,
      'iotDeviceId': iotDeviceId,
      'iotDeviceName': iotDeviceName,
      'isVisibleOnDashboard': isVisibleOnDashboard,
      'currentAQI': currentAQI,
      'currentData': currentData.toJson(),
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'createdBy': createdBy,
      'hasBeenEdited': hasBeenEdited,
      'lastEditedAt': lastEditedAt?.toIso8601String(),
      'lastEditedBy': lastEditedBy,
    };
  }

  String get displayName => '$name - $buildingName';

  /// `true` bila ruangan ini sudah dikaitkan ke sebuah device IoT.
  bool get hasDeviceLink => (iotDeviceId ?? '').trim().isNotEmpty;

  /// Teks siap-pakai untuk badge device pada kartu ruangan:
  /// - nama device yang dikaitkan, atau
  /// - peringatan bila ruangan belum punya device sama sekali.
  String get deviceLabel {
    final name = iotDeviceName?.trim();
    if (name != null && name.isNotEmpty) return name;
    if (!hasDeviceLink) {
      return 'Ruangan ini belum dihubungkan dengan device apapun';
    }
    // Ada iotDeviceId tapi namanya belum termuat (mis. cache lama
    // sebelum backend mengirim iotDeviceName, atau device sedang dialihkan).
    return 'Memuat nama device…';
  }

  bool get hasAnyData =>
      currentData.hasPM25 ||
      currentData.hasPM10 ||
      currentData.hasCO ||
      currentData.hasSO2 ||
      currentData.hasO3 ||
      currentData.hasNO2 ||
      currentData.hasTemperature ||
      currentData.hasHumidity;
}

class RoomData {
  final double? pm25;
  final double? pm10;
  final double? co;
  final double? so2;
  final double? o3;
  final double? no2;
  final double? temperature;
  final double? humidity;
  final DateTime updatedAt;

  RoomData({
    this.pm25,
    this.pm10,
    this.co,
    this.so2,
    this.o3,
    this.no2,
    this.temperature,
    this.humidity,
    required this.updatedAt,
  });

  static double? _n(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    final parsed = double.tryParse(v.toString());
    return parsed;
  }

  factory RoomData.fromJson(Map<String, dynamic> json) {
    return RoomData(
      pm25: _n(json['pm25']),
      pm10: _n(json['pm10']),
      co: _n(json['co']),
      so2: _n(json['so2']),
      o3: _n(json['o3']),
      no2: _n(json['no2']),
      temperature: _n(json['temperature']),
      humidity: _n(json['humidity']),
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'])
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'pm25': pm25,
      'pm10': pm10,
      'co': co,
      'so2': so2,
      'o3': o3,
      'no2': no2,
      'temperature': temperature,
      'humidity': humidity,
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  bool get hasPM25        => pm25 != null;
  bool get hasPM10        => pm10 != null;
  bool get hasCO          => co != null;
  bool get hasSO2         => so2 != null;
  bool get hasO3          => o3 != null;
  bool get hasNO2         => no2 != null;
  bool get hasTemperature => temperature != null;
  bool get hasHumidity    => humidity != null;
}