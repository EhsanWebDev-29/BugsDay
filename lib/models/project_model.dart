class ProjectModel {
  final String id;
  final String name;
  final String ownerUid;
  final int bugCount;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String status; // 'Active Testing', 'Saved offline', 'Stopped'

  ProjectModel({
    required this.id,
    required this.name,
    required this.ownerUid,
    this.bugCount = 0,
    required this.createdAt,
    required this.updatedAt,
    this.status = 'Stopped',
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'ownerUid': ownerUid,
      'bugCount': bugCount,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'status': status,
    };
  }

  factory ProjectModel.fromMap(Map<String, dynamic> map) {
    return ProjectModel(
      id: map['id'] as String,
      name: map['name'] as String,
      ownerUid: map['ownerUid'] as String,
      bugCount: (map['bugCount'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.parse(map['createdAt'] as String),
      updatedAt: DateTime.parse(map['updatedAt'] as String),
      status: map['status'] as String? ?? 'Stopped',
    );
  }

  ProjectModel copyWith({
    String? id,
    String? name,
    String? ownerUid,
    int? bugCount,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? status,
  }) {
    return ProjectModel(
      id: id ?? this.id,
      name: name ?? this.name,
      ownerUid: ownerUid ?? this.ownerUid,
      bugCount: bugCount ?? this.bugCount,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      status: status ?? this.status,
    );
  }
}
