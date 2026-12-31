class Building {
  final String id;
  final String name;
  final String? code;
  final String? description;
  final int roomCount;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? createdBy;
  final bool hasBeenEdited;
  final DateTime? lastEditedAt;
  final String? lastEditedBy;

  Building({
    required this.id,
    required this.name,
    this.code,
    this.description,
    required this.roomCount,
    required this.createdAt,
    required this.updatedAt,
    this.createdBy,
    this.hasBeenEdited = false,
    this.lastEditedAt,
    this.lastEditedBy,
  });

  factory Building.fromJson(Map<String, dynamic> json) {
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

    return Building(
      id: json['_id'] ?? json['id'],
      name: json['name'],
      code: json['code'],
      description: json['description'],
      roomCount: json['roomCount'] ?? 0,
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
      'code': code,
      'description': description,
      'roomCount': roomCount,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'createdBy': createdBy,
      'hasBeenEdited': hasBeenEdited,
      'lastEditedAt': lastEditedAt?.toIso8601String(),
      'lastEditedBy': lastEditedBy,
    };
  }

  String get displayName {
    return code != null ? '$name ($code)' : name;
  }
}