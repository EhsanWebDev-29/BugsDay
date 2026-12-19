import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:uuid/uuid.dart';
import '../models/project_model.dart';

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  static Database? _database;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final Uuid _uuid = const Uuid();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'bugsday.db');

    return await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE projects (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            ownerUid TEXT NOT NULL,
            bugCount INTEGER NOT NULL DEFAULT 0,
            createdAt TEXT NOT NULL,
            updatedAt TEXT NOT NULL,
            status TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE bugs (
            id TEXT PRIMARY KEY,
            projectId TEXT NOT NULL,
            sessionId TEXT NOT NULL,
            seq INTEGER NOT NULL,
            description TEXT NOT NULL,
            localImagePath TEXT NOT NULL,
            cloudinaryUrl TEXT,
            cloudinaryPublicId TEXT,
            createdAt TEXT NOT NULL,
            syncStatus TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE sessions (
            id TEXT PRIMARY KEY,
            projectId TEXT NOT NULL,
            startedAt TEXT NOT NULL,
            endedAt TEXT
          )
        ''');
      },
    );
  }

  /// Check if project name exists for user (case-insensitive)
  Future<bool> doesProjectNameExist(String ownerUid, String name) async {
    final db = await database;
    final trimmedName = name.trim().toLowerCase();

    final List<Map<String, dynamic>> maps = await db.query(
      'projects',
      where: 'ownerUid = ?',
      whereArgs: [ownerUid],
    );

    for (var map in maps) {
      final existingName = (map['name'] as String).trim().toLowerCase();
      if (existingName == trimmedName) {
        return true;
      }
    }
    return false;
  }

  /// Create a new project locally, then sync to Firestore
  Future<ProjectModel> createProject({
    required String name,
    required String ownerUid,
  }) async {
    final db = await database;
    final now = DateTime.now();
    final projectId = _uuid.v4();

    final project = ProjectModel(
      id: projectId,
      name: name.trim(),
      ownerUid: ownerUid,
      bugCount: 0,
      createdAt: now,
      updatedAt: now,
      status: 'Stopped',
    );

    // 1. Write to local SQLite database first
    await db.insert(
      'projects',
      project.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    // 2. Sync to Cloud Firestore
    try {
      await _firestore.collection('projects').doc(projectId).set({
        'name': project.name,
        'ownerUid': project.ownerUid,
        'bugCount': project.bugCount,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      // If offline or Firestore fails, update local status to 'Saved offline'
      final offlineProject = project.copyWith(status: 'Saved offline');
      await db.update(
        'projects',
        offlineProject.toMap(),
        where: 'id = ?',
        whereArgs: [projectId],
      );
      return offlineProject;
    }

    return project;
  }

  /// Fetch all projects for current user sorted by updatedAt descending
  Future<List<ProjectModel>> getProjects(String ownerUid) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'projects',
      where: 'ownerUid = ?',
      whereArgs: [ownerUid],
      orderBy: 'updatedAt DESC',
    );

    return List.generate(maps.length, (i) => ProjectModel.fromMap(maps[i]));
  }

  /// Update project status locally & in Firestore
  Future<void> updateProjectStatus(String projectId, String status) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();

    await db.update(
      'projects',
      {
        'status': status,
        'updatedAt': now,
      },
      where: 'id = ?',
      whereArgs: [projectId],
    );

    try {
      await _firestore.collection('projects').doc(projectId).update({
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  /// Get next sequence number for a project (starts at 1)
  Future<int> getNextSequenceNumber(String projectId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT MAX(seq) as maxSeq FROM bugs WHERE projectId = ?',
      [projectId],
    );
    final maxSeq = result.first['maxSeq'] as int?;
    return (maxSeq ?? 0) + 1;
  }

  /// Start a new session for a project
  Future<String> startSession(String projectId) async {
    final db = await database;
    final sessionId = _uuid.v4();
    final now = DateTime.now().toIso8601String();

    await db.insert('sessions', {
      'id': sessionId,
      'projectId': projectId,
      'startedAt': now,
      'endedAt': null,
    });
    debugPrint('[BugsDayCapture] Started session $sessionId for project $projectId');
    return sessionId;
  }

  /// End an active session
  Future<void> endSession(String sessionId) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    await db.update(
      'sessions',
      {'endedAt': now},
      where: 'id = ?',
      whereArgs: [sessionId],
    );
    debugPrint('[BugsDayCapture] Ended session $sessionId');
  }

  /// Get interrupted session for current user
  Future<Map<String, dynamic>?> getInterruptedSession(String ownerUid) async {
    final db = await database;
    final List<Map<String, dynamic>> results = await db.rawQuery('''
      SELECT s.id as sessionId, s.projectId, s.startedAt, p.name as projectName, p.ownerUid, p.bugCount, p.status
      FROM sessions s
      INNER JOIN projects p ON s.projectId = p.id
      WHERE s.endedAt IS NULL AND p.ownerUid = ?
      ORDER BY s.startedAt DESC
      LIMIT 1
    ''', [ownerUid]);

    if (results.isNotEmpty) {
      debugPrint('[BugsDayCapture] Interrupted session detected: ${results.first}');
      return results.first;
    }
    return null;
  }

  /// Close all interrupted sessions for owner
  Future<void> closeAllInterruptedSessions(String ownerUid) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    await db.rawUpdate('''
      UPDATE sessions
      SET endedAt = ?
      WHERE endedAt IS NULL AND projectId IN (
        SELECT id FROM projects WHERE ownerUid = ?
      )
    ''', [now, ownerUid]);
    debugPrint('[BugsDayCapture] Closed all interrupted sessions for user: $ownerUid');
  }

  /// Close active session for a specific project
  Future<void> closeActiveProjectSession(String projectId) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    await db.update(
      'sessions',
      {'endedAt': now},
      where: 'projectId = ? AND endedAt IS NULL',
      whereArgs: [projectId],
    );
    debugPrint('[BugsDayCapture] [SESSION_END] Closed active session for project $projectId');
  }

  /// Save bug record locally first, then update project bugCount
  Future<void> saveBug(ProjectModel project, Map<String, dynamic> bugData) async {
    final db = await database;
    final now = DateTime.now();
    final bugId = _uuid.v4();

    final int nextSeq = await getNextSequenceNumber(project.id);

    final bugMap = {
      'id': bugId,
      'projectId': project.id,
      'sessionId': bugData['sessionId'] ?? _uuid.v4(),
      'seq': nextSeq,
      'description': bugData['description'],
      'localImagePath': bugData['localImagePath'],
      'cloudinaryUrl': null,
      'cloudinaryPublicId': null,
      'createdAt': now.toIso8601String(),
      'syncStatus': 'local',
    };

    await db.insert('bugs', bugMap);

    // Update project bug count & updatedAt in SQLite
    final newCount = project.bugCount + 1;
    await db.update(
      'projects',
      {
        'bugCount': newCount,
        'updatedAt': now.toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [project.id],
    );

    // Sync bugCount to Firestore
    try {
      await _firestore.collection('projects').doc(project.id).update({
        'bugCount': newCount,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  /// Delete project and all associated bugs and sessions locally from SQLite
  Future<void> deleteProjectLocally(String projectId) async {
    final db = await database;

    // 1. Fetch bugs to delete local image files
    final List<Map<String, dynamic>> bugs = await db.query(
      'bugs',
      where: 'projectId = ?',
      whereArgs: [projectId],
    );

    for (var bug in bugs) {
      final imagePath = bug['localImagePath'] as String?;
      if (imagePath != null) {
        final file = File(imagePath);
        if (file.existsSync()) {
          try {
            file.deleteSync();
            debugPrint('[BugsDayCapture] Deleted local image file: $imagePath');
          } catch (e) {
            debugPrint('[BugsDayCapture] Error deleting local image file: $e');
          }
        }
      }
    }

    // 2. Delete rows from SQLite tables
    await db.delete('bugs', where: 'projectId = ?', whereArgs: [projectId]);
    await db.delete('sessions', where: 'projectId = ?', whereArgs: [projectId]);
    await db.delete('projects', where: 'id = ?', whereArgs: [projectId]);

    debugPrint('[BugsDayCapture] Project $projectId and all local bugs/sessions deleted successfully.');
  }

  /// Get latest active or most recent project for user
  Future<ProjectModel?> getLatestActiveProject(String ownerUid) async {
    final db = await database;
    final List<Map<String, dynamic>> active = await db.query(
      'projects',
      where: 'ownerUid = ? AND status = ?',
      whereArgs: [ownerUid, 'Active Testing'],
      orderBy: 'updatedAt DESC',
      limit: 1,
    );

    if (active.isNotEmpty) {
      return ProjectModel.fromMap(active.first);
    }

    final List<Map<String, dynamic>> all = await db.query(
      'projects',
      where: 'ownerUid = ?',
      whereArgs: [ownerUid],
      orderBy: 'updatedAt DESC',
      limit: 1,
    );

    if (all.isNotEmpty) {
      return ProjectModel.fromMap(all.first);
    }
    return null;
  }
}
