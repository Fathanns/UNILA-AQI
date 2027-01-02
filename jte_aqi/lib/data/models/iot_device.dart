import 'package:flutter/material.dart';

class IoTDevice {
  final String id;
  final String name;
  final String? description;
  final String apiEndpoint;
  final DateTime? lastUpdate;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? createdBy;
  final bool hasBeenEdited;
  final DateTime? lastEditedAt;
  final String? lastEditedBy;

  IoTDevice({
    required this.id,
    required this.name,
    this.description,
    required this.apiEndpoint,
    this.lastUpdate,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.createdBy,
    this.hasBeenEdited = false,
    this.lastEditedAt,
    this.lastEditedBy,
  });

  factory IoTDevice.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic raw) {
      if (raw == null) return null;
      return DateTime.tryParse(raw.toString());
    }

    final createdAt = parseDate(json['createdAt']) ?? DateTime.now();
    final lastEditedAt = parseDate(json['lastEditedAt']);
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

    return IoTDevice(
      id: (json['_id'] ?? json['id']).toString(),
      name: json['name']?.toString() ?? '',
      description: json['description']?.toString(),
      apiEndpoint: json['apiEndpoint']?.toString() ?? '',
      lastUpdate: parseDate(json['lastUpdate']),
      status: json['status']?.toString() ?? 'offline',
      createdAt: createdAt,
      updatedAt: parseDate(json['updatedAt']) ?? DateTime.now(),
      createdBy: createdBy,
      hasBeenEdited: hasBeenEdited,
      lastEditedAt: lastEditedAt,
      lastEditedBy: lastEditedBy,
    );
  }

  IoTDevice copyWith({
    String? name,
    String? description,
    String? apiEndpoint,
    DateTime? lastUpdate,
    String? status,
    DateTime? updatedAt,
    String? createdBy,
    bool? hasBeenEdited,
    DateTime? lastEditedAt,
    String? lastEditedBy,
  }) {
    return IoTDevice(
      id: id,
      name: name ?? this.name,
      description: description ?? this.description,
      apiEndpoint: apiEndpoint ?? this.apiEndpoint,
      lastUpdate: lastUpdate ?? this.lastUpdate,
      status: status ?? this.status,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      createdBy: createdBy ?? this.createdBy,
      hasBeenEdited: hasBeenEdited ?? this.hasBeenEdited,
      lastEditedAt: lastEditedAt ?? this.lastEditedAt,
      lastEditedBy: lastEditedBy ?? this.lastEditedBy,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'apiEndpoint': apiEndpoint,
      'lastUpdate': lastUpdate?.toIso8601String(),
      'status': status,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'createdBy': createdBy,
      'hasBeenEdited': hasBeenEdited,
      'lastEditedAt': lastEditedAt?.toIso8601String(),
      'lastEditedBy': lastEditedBy,
    };
  }

  String get displayStatus {
    return status == 'online' ? 'Online' : 'Offline';
  }

  Color get statusColor {
    return status == 'online' ? Colors.green : Colors.grey;
  }

  bool get isOnline => status == 'online';
}