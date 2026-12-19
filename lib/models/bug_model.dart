class BugModel {
  final String id;
  final String projectId;
  final String sessionId;
  final int seq;
  final String description;
  final String localImagePath;
  final String? cloudinaryUrl;
  final String? cloudinaryPublicId;
  final DateTime createdAt;
  final String syncStatus; // 'local', 'uploading', 'synced'

  BugModel({
    required this.id,
    required this.projectId,
    required this.sessionId,
    required this.seq,
    required this.description,
    required this.localImagePath,
    this.cloudinaryUrl,
    this.cloudinaryPublicId,
    required this.createdAt,
    this.syncStatus = 'local',
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'projectId': projectId,
      'sessionId': sessionId,
      'seq': seq,
      'description': description,
      'localImagePath': localImagePath,
      'cloudinaryUrl': cloudinaryUrl,
      'cloudinaryPublicId': cloudinaryPublicId,
      'createdAt': createdAt.toIso8601String(),
      'syncStatus': syncStatus,
    };
  }

  factory BugModel.fromMap(Map<String, dynamic> map) {
    return BugModel(
      id: map['id'] as String,
      projectId: map['projectId'] as String,
      sessionId: map['sessionId'] as String,
      seq: (map['seq'] as num).toInt(),
      description: map['description'] as String,
      localImagePath: map['localImagePath'] as String,
      cloudinaryUrl: map['cloudinaryUrl'] as String?,
      cloudinaryPublicId: map['cloudinaryPublicId'] as String?,
      createdAt: DateTime.parse(map['createdAt'] as String),
      syncStatus: map['syncStatus'] as String? ?? 'local',
    );
  }
}
