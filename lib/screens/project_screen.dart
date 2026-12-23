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
import '../theme/ladybug_background.dart';
import '../theme/ladybug_button.dart';
import '../theme/ladybug_card.dart';
import '../theme/ladybug_colors.dart';
import '../theme/ladybug_icon.dart';
import '../theme/ladybug_snackbar.dart';
import '../theme/ladybug_typography.dart';

/// Screen displaying the bug sequence log and controls for a project in Ladybug Dark Theme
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
  bool _isDeleting = false;
  File? _lastGeneratedPdf;

  @override
  void initState() {
    super.initState();
    _project = widget.project;
    _loadBugs();
  }

  Future<void> _loadBugs() async {
    final dynamic db = await _dbService.database;
    final List<Map<String, dynamic>> maps = await db.query(
      'bugs',
      where: 'projectId = ?',
      whereArgs: [_project.id],
      orderBy: 'seq ASC',
    );

    final List<BugModel> bugs = List.generate(maps.length, (i) => BugModel.fromMap(maps[i]));

    final List<Map<String, dynamic>> projects = await db.query(
      'projects',
      where: 'id = ?',
      whereArgs: [_project.id],
    );
    if (projects.isNotEmpty) {
      _project = ProjectModel.fromMap(projects.first);
    }

    if (!mounted) return;
    setState(() {
      _bugs = bugs;
      _isLoading = false;
    });

    SyncService.syncUnsyncedBugs(_project.ownerUid);
  }

  Future<void> _resumeTesting() async {
    if (_project.bugCount >= AppConfig.bugLimitPerProject) {
      LadybugSnackBar.show(
        context,
        message: 'This project has 100 bugs. Generate PDF or start a new project.',
        type: SnackBarType.error,
      );
      return;
    }

    final bool hasOverlay = await NativeOverlayService.checkOverlayPermission();
    if (!hasOverlay) {
      await NativeOverlayService.requestOverlayPermission();
      return;
    }

    final bool grantedMedia = await NativeOverlayService.requestMediaProjection();
    if (!grantedMedia) {
      if (!mounted) return;
      LadybugSnackBar.show(
        context,
        message: 'Screen capture permission is required to resume testing.',
        type: SnackBarType.info,
      );
      return;
    }

    final bool started = await NativeOverlayService.startOverlayService(
      projectName: _project.name,
      badgeCount: _project.bugCount,
    );

    if (!started) {
      debugPrint('[BugsDayCapture] Resume testing service start failed.');
      if (!mounted) return;
      LadybugSnackBar.show(
        context,
        message: 'Could not start testing overlay. Please try again.',
        type: SnackBarType.error,
      );
      return;
    }

    await _dbService.closeAllInterruptedSessions(_project.ownerUid);
    await _dbService.startSession(_project.id);
    await _dbService.updateProjectStatus(_project.id, 'Active Testing');

    await NativeOverlayService.minimizeApp();
  }

  Future<File?> _generatePdfFile() async {
    if (_bugs.isEmpty) {
      LadybugSnackBar.show(
        context,
        message: 'No bugs captured in this project yet.',
        type: SnackBarType.info,
      );
      return null;
    }

    setState(() {
      _isGeneratingPdf = true;
    });

    try {
      final File pdfFile = await PdfService.generatePdf(
        project: _project,
        bugs: _bugs,
      );

      _lastGeneratedPdf = pdfFile;
      return pdfFile;
    } catch (e) {
      if (!mounted) return null;
      LadybugSnackBar.show(
        context,
        message: 'Failed to generate PDF: ${e.toString()}',
        type: SnackBarType.error,
      );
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
    final File? file = await _generatePdfFile();
    if (file != null && mounted) {
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        LadybugSnackBar.build(
          message: 'PDF saved to Downloads/BugsDay',
          type: SnackBarType.success,
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: 'OPEN',
            textColor: Colors.white,
            onPressed: () async {
              final bool opened = await NativeOverlayService.openPdfFile(file.path);
              if (!opened && mounted) {
                LadybugSnackBar.show(
                  context,
                  message: 'No PDF viewer app found or could not open file.',
                  type: SnackBarType.error,
                );
              }
            },
          ),
        ),
      );
    }
  }

  Future<void> _handleSharePdf() async {
    final File? file = _lastGeneratedPdf ?? await _generatePdfFile();
    if (file != null) {
      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'BugsDay Bug Report - ${_project.name}',
      );
    }
  }

  void _showDeleteConfirmation() {
    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: LadybugColors.cardBackground,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: LadybugColors.cardBorder),
          ),
          title: Text('Delete project?', style: LadybugTypography.bodyBold.copyWith(fontSize: 18)),
          content: Text(
            'This deletes the project, all its bugs, all captured images, and all cloud data. This cannot be undone. PDF files already saved in Downloads will not be deleted.',
            style: LadybugTypography.caption.copyWith(fontSize: 14),
          ),
          actions: [
            TextButton(
              onPressed: _isDeleting ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel', style: TextStyle(color: LadybugColors.textCaption)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: LadybugColors.textError,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: _isDeleting
                  ? null
                  : () async {
                      final Stopwatch deleteStopwatch = Stopwatch()..start();
                      final NavigatorState dialogNavigator = Navigator.of(dialogContext);
                      final NavigatorState navigator = Navigator.of(context);
                      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

                      setDialogState(() {
                        _isDeleting = true;
                      });

                      debugPrint('[BugsDayCapture] Initiating optimistic delete for project ${_project.id}');

                      // 1. Optimistically delete local project in SQLite
                      await _dbService.deleteProjectLocally(_project.id);
                      deleteStopwatch.stop();
                      debugPrint('[PERF] Delete tap to UI update took ${deleteStopwatch.elapsedMilliseconds} ms');

                      // 2. Instantly close dialog & return to Home
                      if (mounted) {
                        dialogNavigator.pop();
                        navigator.pop(true);
                        messenger.showSnackBar(
                          LadybugSnackBar.build(
                            message: 'Project deleted successfully.',
                            type: SnackBarType.success,
                          ),
                        );
                      }

                      // 3. Background Cloud Function deletion
                      final Stopwatch cloudStopwatch = Stopwatch()..start();
                      try {
                        final HttpsCallable callable = FirebaseFunctions.instanceFor(region: 'asia-south1')
                            .httpsCallable('deleteProject');

                        final HttpsCallableResult response = await callable.call({
                          'projectId': _project.id,
                        });
                        cloudStopwatch.stop();
                        debugPrint('[PERF] Cloud Function response took ${cloudStopwatch.elapsedMilliseconds} ms');
                        debugPrint('[BugsDayCapture] Cloud Function deleteProject response: ${response.data}');
                      } catch (e, stack) {
                        cloudStopwatch.stop();
                        debugPrint('[PERF] Cloud Function failed in ${cloudStopwatch.elapsedMilliseconds} ms: $e\n$stack');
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
    final String todayDate = DateFormat('d MMM yyyy').format(DateTime.now());
    final bool isWarningLimit = _project.bugCount >= AppConfig.warningBugLimit && _project.bugCount < AppConfig.bugLimitPerProject;
    final bool isMaxLimit = _project.bugCount >= AppConfig.bugLimitPerProject;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: LadybugColors.bgGradientStart,
        elevation: 0,
        title: Text(
          _project.name,
          style: LadybugTypography.titleMedium,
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
            color: LadybugColors.cardBackground,
            onSelected: (val) {
              if (val == 'delete') {
                _showDeleteConfirmation();
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'delete',
                child: Text('Delete Project', style: TextStyle(color: LadybugColors.textError)),
              ),
            ],
          ),
        ],
      ),
      body: LadybugBackground(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _loadBugs,
                  color: LadybugColors.btnGradientMid1,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Header Glass Summary Card
                        LadybugCard(
                          showRedTopBorder: true,
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _project.name,
                                style: LadybugTypography.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Bug Report • Generated $todayDate',
                                style: LadybugTypography.caption,
                              ),
                              const SizedBox(height: 12),
                              // Red Pill Badge
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: LadybugColors.statusActiveBg,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: LadybugColors.statusActiveText.withValues(alpha: 0.5),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const LadybugIconWidget(size: 16.0, showGlow: false),
                                    const SizedBox(width: 6),
                                    Text(
                                      '${_project.bugCount} Bugs Captured',
                                      style: const TextStyle(
                                        color: LadybugColors.statusActiveText,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Limit Banners
                        if (isWarningLimit)
                          Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: LadybugColors.statusActiveBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: LadybugColors.textError),
                            ),
                            child: const Row(
                              children: [
                                Icon(Icons.warning_amber_rounded, color: LadybugColors.textError),
                                SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '80 bugs saved. Limit is 100.',
                                    style: TextStyle(color: LadybugColors.textError, fontWeight: FontWeight.bold),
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
                              color: LadybugColors.statusActiveBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: LadybugColors.textError),
                            ),
                            child: const Row(
                              children: [
                                Icon(Icons.block, color: LadybugColors.textError),
                                SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'This project has 100 bugs. Generate PDF or start a new project.',
                                    style: TextStyle(color: LadybugColors.textError, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                          ),

                        // Section Heading
                        Text(
                          'Bug Sequence Log (${_bugs.length} Issues)',
                          style: LadybugTypography.sectionHeading,
                        ),
                        const SizedBox(height: 12),

                        // Bug List Cards
                        if (_isLoading)
                          const Center(
                            child: Padding(
                              padding: EdgeInsets.all(24.0),
                              child: CircularProgressIndicator(color: LadybugColors.btnGradientMid1),
                            ),
                          )
                        else if (_bugs.isEmpty)
                          LadybugCard(
                            child: Center(
                              child: Column(
                                children: [
                                  const Icon(Icons.bug_report_outlined, size: 48, color: LadybugColors.textCaption),
                                  const SizedBox(height: 10),
                                  Text(
                                    'No bugs recorded yet in this project.',
                                    style: LadybugTypography.caption.copyWith(fontSize: 14),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: _bugs.length,
                            separatorBuilder: (context, index) => const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final BugModel bug = _bugs[index];
                              return _buildBugCard(bug);
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),

              // Fixed Bottom Action Bar
              Container(
                padding: const EdgeInsets.all(16.0),
                decoration: BoxDecoration(
                  color: LadybugColors.bgGradientStart.withValues(alpha: 0.92),
                  border: const Border(
                    top: BorderSide(color: LadybugColors.cardBorder, width: 1.0),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Resume Testing Glossy Button
                    LadybugButton(
                      text: 'Resume Testing',
                      icon: Icons.play_arrow,
                      onPressed: isMaxLimit ? null : _resumeTesting,
                    ),
                    const SizedBox(height: 10),

                    // Outlined Buttons Row
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _isGeneratingPdf ? null : _handleGeneratePdf,
                            icon: _isGeneratingPdf
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: LadybugColors.textError,
                                    ),
                                  )
                                : const Icon(Icons.picture_as_pdf, size: 18, color: LadybugColors.textWhite),
                            label: const Text(
                              'Generate PDF',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: LadybugColors.textWhite),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: LadybugColors.cardBorder),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _isGeneratingPdf ? null : _handleSharePdf,
                            icon: const Icon(Icons.share, size: 18, color: LadybugColors.textWhite),
                            label: const Text(
                              'Share PDF',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: LadybugColors.textWhite),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: LadybugColors.cardBorder),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          height: 28,
                          width: 1,
                          color: LadybugColors.cardBorder,
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Delete Project',
                          icon: const Icon(Icons.delete_outline, color: LadybugColors.textError),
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
      ),
    );
  }

  Widget _buildBugCard(BugModel bug) {
    final File bugFile = File(bug.localImagePath);
    final bool hasImage = bugFile.existsSync();
    final String timeStr = DateFormat('hh:mm a').format(bug.createdAt);

    return LadybugCard(
      padding: const EdgeInsets.all(12.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Thumbnail Frame on Left
          Container(
            width: 70,
            height: 70,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: const Color(0xFF121216),
              border: Border.all(color: LadybugColors.cardBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: hasImage
                ? Image.file(
                    bugFile,
                    fit: BoxFit.cover,
                  )
                : const Icon(Icons.image_not_supported, color: LadybugColors.textCaption),
          ),
          const SizedBox(width: 12),

          // Bug Info on Right
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bug #${bug.seq.toString().padLeft(2, '0')}',
                  style: LadybugTypography.bodyBold.copyWith(
                    color: LadybugColors.textError,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  bug.description,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: LadybugTypography.bodyRegular.copyWith(fontSize: 13),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.brightness_1, size: 6, color: LadybugColors.textCaption),
                    const SizedBox(width: 4),
                    Text(
                      timeStr,
                      style: LadybugTypography.caption,
                    ),
                    const Spacer(),
                    if (bug.syncStatus == 'synced')
                      const Icon(Icons.cloud_done, size: 16, color: Colors.green)
                    else
                      const Icon(Icons.cloud_off, size: 16, color: LadybugColors.textCaption),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
