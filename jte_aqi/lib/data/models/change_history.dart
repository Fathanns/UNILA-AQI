enum ChangeHistoryEntityType {
  building,
  room,
  iotDevice,
}

extension ChangeHistoryEntityTypeX on ChangeHistoryEntityType {
  String get apiValue {
    switch (this) {
      case ChangeHistoryEntityType.building:
        return 'building';
      case ChangeHistoryEntityType.room:
        return 'room';
      case ChangeHistoryEntityType.iotDevice:
        return 'iot_device';
    }
  }

  String get displayLabel {
    switch (this) {
      case ChangeHistoryEntityType.building:
        return 'Gedung';
      case ChangeHistoryEntityType.room:
        return 'Ruangan';
      case ChangeHistoryEntityType.iotDevice:
        return 'Device IoT';
    }
  }
}

class ChangeHistoryEntry {
  final String id;
  final String entityType;
  final String entityId;
  final String action; // 'create' | 'update'
  final DateTime editedAt;
  final String? editedBy;
  final Map<String, dynamic> snapshot;

  ChangeHistoryEntry({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.action,
    required this.editedAt,
    this.editedBy,
    required this.snapshot,
  });

  bool get isInitialCreate => action == 'create';

  String get displayEditedBy {
    final trimmed = editedBy?.trim() ?? '';
    return trimmed.isNotEmpty ? trimmed : '-';
  }

  String get buildingName => _readString('name');
  String get buildingCode => _readString('code');
  String get buildingDescription => _readString('description');

  String get roomName => _readString('name');
  String get roomBuildingName => _readString('buildingName');
  String get roomIotDeviceName {
    final val = (snapshot['iotDeviceName'] ?? '').toString().trim();
    return val.isNotEmpty ? val : 'Tidak ada';
  }

  bool get roomIsVisibleOnDashboard =>
      snapshot['isVisibleOnDashboard'] != false;

  String get deviceName => _readString('name');
  String get deviceDescription => _readString('description');
  String get deviceApiEndpoint => _readString('apiEndpoint');

  String _readString(String key) {
    final raw = snapshot[key];
    if (raw == null) return '-';
    final text = raw.toString().trim();
    return text.isNotEmpty ? text : '-';
  }

  factory ChangeHistoryEntry.fromJson(Map<String, dynamic> json) {
    final rawSnapshot = json['snapshot'];
    final parsedSnapshot = rawSnapshot is Map
        ? Map<String, dynamic>.from(rawSnapshot)
        : <String, dynamic>{};

    final rawEditedBy = json['editedBy'];
    final editedByStr =
        rawEditedBy != null && rawEditedBy.toString().trim().isNotEmpty
            ? rawEditedBy.toString().trim()
            : null;

    return ChangeHistoryEntry(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      entityType: (json['entityType'] ?? '').toString(),
      entityId: (json['entityId'] ?? '').toString(),
      action: (json['action'] ?? 'update').toString(),
      editedAt: json['editedAt'] != null
          ? (DateTime.tryParse(json['editedAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
      editedBy: editedByStr,
      snapshot: parsedSnapshot,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'entityType': entityType,
      'entityId': entityId,
      'action': action,
      'editedAt': editedAt.toIso8601String(),
      'editedBy': editedBy,
      'snapshot': snapshot,
    };
  }
}