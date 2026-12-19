class Building {
  final String id;
  final String name;
  final String? code;
  final String? description;
  final int roomCount;
  final DateTime createdAt;
  final DateTime updatedAt;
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
    this.lastEditedAt,
    this.lastEditedBy,
  });

  factory Building.fromJson(Map<String, dynamic> json) {
    return Building(
      id: json['_id'] ?? json['id'],
      name: json['name'],
      code: json['code'],
      description: json['description'],
      roomCount: json['roomCount'] ?? 0,
      createdAt: DateTime.parse(json['createdAt']),
      updatedAt: DateTime.parse(json['updatedAt']),
      lastEditedAt: json['lastEditedAt'] != null
          ? DateTime.tryParse(json['lastEditedAt'].toString())
          : null,
      lastEditedBy: json['lastEditedBy'] is Map
          ? json['lastEditedBy']['username']?.toString()
          : json['lastEditedBy']?.toString(),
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
      'lastEditedAt': lastEditedAt?.toIso8601String(),
      'lastEditedBy': lastEditedBy,
    };
  }

  String get displayName {
    return code != null ? '$name ($code)' : name;
  }
}
