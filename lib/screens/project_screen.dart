import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../config/app_config.dart';
import '../models/bug_model.dart';
import '../models/project_model.dart';
import '../services/database_service.dart';
import '../services/overlay_service.dart';
import '../services/pdf_service.dart';
import '../services/sync_service.dart';

class ProjectScreen extends StatefulWidget {
  final ProjectModel project;

  const ProjectScreen({
    super.key,
    required this.project,
  });

  @override
  State<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends State<ProjectScreen> {
  final DatabaseService _dbService = DatabaseService();

  late ProjectModel _project;
  List<BugModel> _bugs = [];
  bool _isLoading = true;
  bool _isGeneratingPdf = false;
  File? _lastGeneratedPdf;

  @override
  void initState() {
    super.initState();
    _project = widget.project;
    _loadBugs();
  }

  Future<void> _loadBugs() async {
    final db = await _dbService.database;
    final List<Map<String, dynamic>> maps = await db.query(
      'bugs',
      where: 'projectId = ?',
      whereArgs: [_project.id],
      orderBy: 'seq ASC',
    );

    final bugs = List.generate(maps.length, (i) => BugModel.fromMap(maps[i]));

    // Refresh project details
    final projects = await db.query(
      'projects',
      where: 'id = ?',
      whereArgs: [_project.id],
    );
    if (projects.isNotEmpty) {
      _project = ProjectModel.fromMap(projects.first);
    }

    if (mounted) {
      setState(() {
        _bugs = bugs;
        _isLoading = false;
      });
    }

    // Attempt background sync for unsynced local bugs
    SyncService.syncUnsyncedBugs(_project.ownerUid);
  }

  Future<void> _resumeTesting() async {
    if (_project.bugCount >= AppConfig.bugLimitPerProject) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This project has 100 bugs. Generate PDF or start a new project.'),
          backgroundColor: Color(0xFFD32F2F),
        ),
      );
      return;
    }

    // 1. Check & Request Permissions
    final hasOverlay = await NativeOverlayService.checkOverlayPermission();
    if (!hasOverlay) {
      await NativeOverlayService.requestOverlayPermission();
      return;
    }

    final grantedMedia = await NativeOverlayService.requestMediaProjection();
    if (!grantedMedia) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Screen capture permission is required to resume testing.')),
        );
      }
      return;
    }

    // 2. Start OverlayService FIRST (waits for [SERVICE_READY])
    final bool started = await NativeOverlayService.startOverlayService(
      projectName: _project.name,
      badgeCount: _project.bugCount,
    );

    if (!started) {
      debugPrint('[BugsDayCapture] Resume testing service start failed.');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not start testing overlay. Please try again.'),
            backgroundColor: Color(0xFFD32F2F),
          ),
        );
      }
      return;
    }

    // 3. Service confirmed running! Close old sessions, start new session, and update status
    await _dbService.closeAllInterruptedSessions(_project.ownerUid);
    await _dbService.startSession(_project.id);
    await _dbService.updateProjectStatus(_project.id, 'Active Testing');

    await NativeOverlayService.minimizeApp();
  }

  Future<File?> _generatePdfFile() async {
    if (_bugs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No bugs captured in this project yet.')),
      );
      return null;
    }

    setState(() {
      _isGeneratingPdf = true;
    });

    try {
      final pdfFile = await PdfService.generatePdf(
        project: _project,
        bugs: _bugs,
      );

      _lastGeneratedPdf = pdfFile;
      return pdfFile;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to generate PDF: ${e.toString()}')),
        );
      }
      return null;
    } finally {
      if (mounted) {
        setState(() {
          _isGeneratingPdf = false;
        });
      }
    }
  }

  Future<void> _handleGeneratePdf() async {
    final file = await _generatePdfFile();
    if (file != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('PDF saved to Downloads/BugsDay'),
          backgroundColor: const Color(0xFF3D6B35),
          action: SnackBarAction(
            label: 'OPEN',
            textColor: Colors.white,
            onPressed: () async {
              final opened = await NativeOverlayService.openPdfFile(file.path);
              if (!opened && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('No PDF viewer app found or could not open file.'),
                    backgroundColor: Color(0xFFD32F2F),
                  ),
                );
              }
            },
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Future<void> _handleSharePdf() async {
    final file = _lastGeneratedPdf ?? await _generatePdfFile();
    if (file != null) {
      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'BugsDay Bug Report - ${_project.name}',
      );
    }
  }

  bool _isDeleting = false;

  void _showDeleteConfirmation() {
    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Delete project?'),
          content: const Text(
            'This deletes the project, all its bugs, all captured images, and all cloud data. This cannot be undone. PDF files already saved in Downloads will not be deleted.',
          ),
          actions: [
            TextButton(
              onPressed: _isDeleting ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD32F2F),
                foregroundColor: Colors.white,
              ),
              onPressed: _isDeleting
                  ? null
                  : () async {
                      final NavigatorState dialogNavigator = Navigator.of(dialogContext);
                      final NavigatorState navigator = Navigator.of(context);
                      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

                      setDialogState(() {
                        _isDeleting = true;
                      });

                      debugPrint('[BugsDayCapture] Initiating Cloud Function deleteProject for project ${_project.id}');

                      try {
                        final callable = FirebaseFunctions.instanceFor(region: 'asia-south1')
                            .httpsCallable('deleteProject');

                        final response = await callable.call({
                          'projectId': _project.id,
                        });

                        debugPrint('[BugsDayCapture] Cloud Function deleteProject response: ${response.data}');

                        // Delete local SQLite data & images
                        await _dbService.deleteProjectLocally(_project.id);
                        debugPrint('[BugsDayCapture] Local project ${_project.id} deleted.');

                        if (!mounted) return;
                        dialogNavigator.pop(); // Close dialog
                        navigator.pop(true); // Pop ProjectScreen
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Project deleted successfully.'),
                            backgroundColor: Color(0xFF3D6B35),
                          ),
                        );
                      } catch (e, stack) {
                        debugPrint('[BugsDayCapture] Raw error calling deleteProject Cloud Function: $e\n$stack');

                        if (!mounted) return;
                        setDialogState(() {
                          _isDeleting = false;
                        });
                        dialogNavigator.pop();
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Could not delete project from cloud. Please try again.'),
                            backgroundColor: Color(0xFFD32F2F),
                            duration: Duration(seconds: 4),
                          ),
                        );
                      }
                    },
              child: _isDeleting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Delete'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final todayDate = DateFormat('MMM d, yyyy').format(DateTime.now());
    final bool isWarningLimit = _project.bugCount >= AppConfig.warningBugLimit && _project.bugCount < AppConfig.bugLimitPerProject;
    final bool isMaxLimit = _project.bugCount >= AppConfig.bugLimitPerProject;

    return Scaffold(
      backgroundColor: const Color(0xFFFAF7EE),
      appBar: AppBar(
        backgroundColor: const Color(0xFF3D6B35),
        title: Text(
          _project.name,
          style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            tooltip: 'Share PDF',
            icon: const Icon(Icons.share, color: Colors.white),
            onPressed: _handleSharePdf,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white),
            onSelected: (val) {
              if (val == 'delete') {
                _showDeleteConfirmation();
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'delete',
                child: Text('Delete Project', style: TextStyle(color: Color(0xFFD32F2F))),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                onRefresh: _loadBugs,
                color: const Color(0xFF3D6B35),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Card (Beige background, Dark Green border)
                      Container(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFAF7EE),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFF3D6B35), width: 1.5),
                        ),
                        padding: const EdgeInsets.all(16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _project.name,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF2E312D),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Bug Report • Generated $todayDate',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey.shade700,
                              ),
                            ),
                            const SizedBox(height: 12),
                            // Dark Green Pill
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF3D6B35),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                '${_project.bugCount} Bugs Captured',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Bug limit banners
                      if (isWarningLimit)
                        Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.orange.shade50,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.orange),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.warning_amber_rounded, color: Colors.orange),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '80 bugs saved. Limit is 100.',
                                  style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ),
                        ),

                      if (isMaxLimit)
                        Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.red.shade50,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFD32F2F)),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.block, color: Color(0xFFD32F2F)),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'This project has 100 bugs. Generate PDF or start a new project.',
                                  style: TextStyle(color: Color(0xFFD32F2F), fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ),
                        ),

                      // Section Heading
                      Text(
                        'Bug Sequence Log (${_bugs.length} Issues)',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF2E312D),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Bug Sequence Cards List
                      if (_isLoading)
                        const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24.0),
                            child: CircularProgressIndicator(color: Color(0xFF3D6B35)),
                          ),
                        )
                      else if (_bugs.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE0E0E0)),
                          ),
                          child: const Column(
                            children: [
                              Icon(Icons.bug_report_outlined, size: 48, color: Colors.grey),
                              SizedBox(height: 10),
                              Text(
                                'No bugs recorded yet in this project.',
                                style: TextStyle(color: Colors.grey, fontSize: 14),
                              ),
                            ],
                          ),
                        )
                      else
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _bugs.length,
                          separatorBuilder: (context, index) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final bug = _bugs[index];
                            return _buildBugCard(bug);
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),

            // Fixed Bottom Action Area
            Container(
              padding: const EdgeInsets.all(16.0),
              decoration: const BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, -2)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Full width Resume Testing Button
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: isMaxLimit ? null : _resumeTesting,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text(
                        'Resume Testing',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF3D6B35),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: Colors.grey.shade400,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Outlined Generate PDF, Share PDF & Delete Project Row
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isGeneratingPdf ? null : _handleGeneratePdf,
                          icon: _isGeneratingPdf
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF3D6B35)),
                                )
                              : const Icon(Icons.picture_as_pdf, size: 18),
                          label: const Text('Generate PDF', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF3D6B35),
                            side: const BorderSide(color: Color(0xFF3D6B35)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isGeneratingPdf ? null : _handleSharePdf,
                          icon: const Icon(Icons.share, size: 18),
                          label: const Text('Share PDF', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF3D6B35),
                            side: const BorderSide(color: Color(0xFF3D6B35)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        height: 28,
                        width: 1,
                        color: Colors.grey.shade300,
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Delete Project',
                        icon: const Icon(Icons.delete_outline, color: Color(0xFFD32F2F)),
                        onPressed: _showDeleteConfirmation,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBugCard(BugModel bug) {
    final bugFile = File(bug.localImagePath);
    final hasImage = bugFile.existsSync();
    final timeStr = DateFormat('hh:mm a').format(bug.createdAt);

    return Card(
      color: Colors.white,
      elevation: 1.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE0E0E0), width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Thumbnail Image on Left
            Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: const Color(0xFFFAF7EE),
                border: Border.all(color: Colors.grey.shade300),
              ),
              clipBehavior: Clip.antiAlias,
              child: hasImage
                  ? Image.file(
                      bugFile,
                      fit: BoxFit.cover,
                    )
                  : const Icon(Icons.image_not_supported, color: Colors.grey),
            ),
            const SizedBox(width: 12),

            // Details on Right
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bug #${bug.seq.toString().padLeft(2, '0')}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF3D6B35),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    bug.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF2E312D),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.brightness_1, size: 6, color: Colors.grey.shade500),
                      const SizedBox(width: 4),
                      Text(
                        timeStr,
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade600,
                        ),
                      ),
                      const Spacer(),
                      if (bug.syncStatus == 'synced')
                        const Icon(Icons.cloud_done, size: 16, color: Colors.green)
                      else
                        const Icon(Icons.cloud_off, size: 16, color: Colors.grey),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
