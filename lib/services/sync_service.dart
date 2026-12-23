import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';
import 'cloudinary_service.dart';
import 'database_service.dart';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      debugPrint('[BugsDayCapture] Workmanager task executing: $task');
      WidgetsFlutterBinding.ensureInitialized();
      await Firebase.initializeApp();

      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await SyncService.syncUnsyncedBugs(user.uid);
      }
      return true;
    } catch (e) {
      debugPrint('[BugsDayCapture] Workmanager task error: $e');
      return false;
    }
  });
}

class SyncService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// Initialize Workmanager periodic background sync
  static Future<void> initializeWorkmanager() async {
    try {
      await Workmanager().initialize(
        callbackDispatcher,
      );

      await Workmanager().registerPeriodicTask(
        'bugsday_sync_task',
        'sync_offline_bugs',
        frequency: const Duration(minutes: 15),
        constraints: Constraints(
          networkType: NetworkType.connected,
        ),
      );
      debugPrint('[BugsDayCapture] Workmanager background sync initialized (15 min interval)');
    } catch (e) {
      debugPrint('[BugsDayCapture] Error initializing Workmanager: $e');
    }
  }

  /// Sync all unsynced local bugs for user
  static Future<void> syncUnsyncedBugs(String ownerUid) async {
    final dbService = DatabaseService();
    final db = await dbService.database;

    final List<Map<String, dynamic>> unsyncedBugs = await db.query(
      'bugs',
      where: 'syncStatus = ?',
      whereArgs: ['local'],
    );

    if (unsyncedBugs.isEmpty) {
      debugPrint('[BugsDayCapture] No local unsynced bugs to upload.');
      return;
    }

    final Stopwatch syncStopwatch = Stopwatch()..start();
    debugPrint('[BugsDayCapture] Found ${unsyncedBugs.length} unsynced bugs. Starting parallel sync (limit 3)...');

    // Process bugs in parallel batches of 3
    const int concurrencyLimit = 3;
    for (int i = 0; i < unsyncedBugs.length; i += concurrencyLimit) {
      final batch = unsyncedBugs.skip(i).take(concurrencyLimit);
      await Future.wait(batch.map((bugMap) => _syncSingleBug(bugMap, ownerUid, db)));
    }

    syncStopwatch.stop();
    debugPrint('[PERF] Sync total took ${syncStopwatch.elapsedMilliseconds} ms for ${unsyncedBugs.length} bugs');

    // Update project sync status locally
    final List<Map<String, dynamic>> remainingUnsynced = await db.query(
      'bugs',
      where: 'syncStatus = ?',
      whereArgs: ['local'],
    );

    if (remainingUnsynced.isEmpty) {
      // All synced!
      final projects = await dbService.getProjects(ownerUid);
      for (var proj in projects) {
        if (proj.status == 'Saved offline') {
          await dbService.updateProjectStatus(proj.id, 'Stopped');
        }
      }
    }
  }

  /// Sync a single bug item
  static Future<void> _syncSingleBug(
    Map<String, dynamic> bugMap,
    String ownerUid,
    dynamic db,
  ) async {
    final bugId = bugMap['id'] as String;
    final projectId = bugMap['projectId'] as String;
    final localImagePath = bugMap['localImagePath'] as String;
    final description = bugMap['description'] as String;
    final seq = bugMap['seq'] as int;
    final imageFile = File(localImagePath);

    if (!await imageFile.exists()) {
      debugPrint('[BugsDayCapture] Local image file does not exist: $localImagePath');
      return;
    }

    try {
      final uploadResult = await CloudinaryService.uploadImage(
        imageFile: imageFile,
        uid: ownerUid,
        projectId: projectId,
      );

      if (uploadResult != null) {
        await _firestore
            .collection('projects')
            .doc(projectId)
            .collection('bugs')
            .doc(bugId)
            .set({
          'seq': seq,
          'description': description,
          'imageUrl': uploadResult.secureUrl,
          'cloudinaryPublicId': uploadResult.publicId,
          'createdAt': FieldValue.serverTimestamp(),
        });

        await db.update(
          'bugs',
          {
            'syncStatus': 'synced',
            'cloudinaryUrl': uploadResult.secureUrl,
            'cloudinaryPublicId': uploadResult.publicId,
          },
          where: 'id = ?',
          whereArgs: [bugId],
        );

        debugPrint('[BugsDayCapture] Bug $bugId synced successfully!');
      } else {
        debugPrint('[BugsDayCapture] Cloudinary upload failed for bug $bugId.');
      }
    } catch (e) {
      debugPrint('[BugsDayCapture] Error syncing bug $bugId: $e');
    }
  }
}
