import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../config/app_config.dart';
import '../models/project_model.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/overlay_service.dart';
import '../services/sync_service.dart';
import '../theme/ladybug_background.dart';
import '../theme/ladybug_button.dart';
import '../theme/ladybug_card.dart';
import '../theme/ladybug_colors.dart';
import '../theme/ladybug_icon.dart';
import '../theme/ladybug_snackbar.dart';
import '../theme/ladybug_typography.dart';
import 'editor_screen.dart';
import 'project_screen.dart';
import 'settings_screen.dart';

class HomeScreenWrapper extends StatefulWidget {
  const HomeScreenWrapper({super.key});

  @override
  State<HomeScreenWrapper> createState() => _HomeScreenWrapperState();
}

class _HomeScreenWrapperState extends State<HomeScreenWrapper> {
  int _currentIndex = 0;

  final List<Widget> _pages = const [
    HomeScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _pages[_currentIndex],
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: LadybugColors.bgGradientStart.withValues(alpha: 0.92),
          border: const Border(
            top: BorderSide(color: LadybugColors.cardBorder, width: 1.0),
          ),
        ),
        child: BottomNavigationBar(
          currentIndex: _currentIndex,
          selectedItemColor: LadybugColors.textError,
          unselectedItemColor: LadybugColors.textCaption,
          backgroundColor: Colors.transparent,
          elevation: 0,
          onTap: (index) {
            setState(() {
              _currentIndex = index;
            });
          },
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.settings),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final AuthService _authService = AuthService();
  final DatabaseService _dbService = DatabaseService();
  final TextEditingController _projectNameController = TextEditingController();

  List<ProjectModel> _projects = [];
  bool _isLoading = true;
  bool _isCreatingProject = false;
  bool _showHelperBox = true;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    _checkHelperBoxSeen();
    _loadProjects();
    _checkInterruptedSession();

    _projectNameController.addListener(() {
      setState(() {
        _nameError = null;
      });
    });

    NativeOverlayService.onScreenCapturedCallback = (imagePath) async {
      debugPrint('[BugsDayCapture] onScreenCapturedCallback received path: $imagePath');
      final user = _authService.currentUser;
      if (user == null) return;
      final activeProject = await _dbService.getLatestActiveProject(user.uid);
      if (activeProject != null && mounted) {
        final result = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (context) => EditorScreen(
              imagePath: imagePath,
              project: activeProject,
            ),
          ),
        );
        debugPrint('[BugsDayCapture] Editor returned result: $result. Reloading projects & minimizing app back to background...');
        await _loadProjects();
        await NativeOverlayService.minimizeApp();
      }
    };

    NativeOverlayService.onTakePhotoCallback = () async {
      debugPrint('[BugsDayCapture] onTakePhotoCallback triggered');
      final user = _authService.currentUser;
      if (user == null) return;
      final activeProject = await _dbService.getLatestActiveProject(user.uid);
      if (activeProject == null) return;

      final picker = ImagePicker();
      final XFile? photo = await picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1440,
        maxHeight: 1440,
        imageQuality: 80,
      );

      if (photo != null && mounted) {
        final result = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (context) => EditorScreen(
              imagePath: photo.path,
              project: activeProject,
            ),
          ),
        );
        debugPrint('[BugsDayCapture] Photo Editor returned result: $result. Reloading projects & minimizing app back to background...');
        await _loadProjects();
        await NativeOverlayService.minimizeApp();
      }
    };

    NativeOverlayService.onStopTestingCallback = () async {
      debugPrint('[BugsDayCapture] onStopTestingCallback triggered from floating menu');
      final user = _authService.currentUser;
      if (user == null) return;
      final activeProject = await _dbService.getLatestActiveProject(user.uid);
      if (activeProject != null && mounted) {
        await _dbService.closeActiveProjectSession(activeProject.id);
        await _dbService.updateProjectStatus(activeProject.id, 'Stopped');
        await _loadProjects();
        if (mounted) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => ProjectScreen(project: activeProject),
            ),
          );
        }
      }
    };

    SyncService.initializeWorkmanager();
  }

  @override
  void dispose() {
    _projectNameController.dispose();
    super.dispose();
  }

  Future<void> _checkHelperBoxSeen() async {
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getBool('has_seen_start_helper_box') ?? false;
    setState(() {
      _showHelperBox = !seen;
    });
  }

  Future<void> _markHelperBoxSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('has_seen_start_helper_box', true);
    setState(() {
      _showHelperBox = false;
    });
  }

  Future<void> _loadProjects() async {
    final user = _authService.currentUser;
    if (user == null) return;

    final projects = await _dbService.getProjects(user.uid);
    if (mounted) {
      setState(() {
        _projects = projects;
        _isLoading = false;
      });
    }
  }

  Future<void> _checkInterruptedSession() async {
    final user = _authService.currentUser;
    if (user == null) return;

    // Do NOT show recovery dialog if testing session is currently active and running!
    final bool isServiceRunning = await NativeOverlayService.isOverlayServiceRunning();
    if (isServiceRunning) {
      debugPrint('[BugsDayCapture] Native OverlayService is actively running. Skipping recovery dialog.');
      return;
    }

    final interrupted = await _dbService.getInterruptedSession(user.uid);
    if (interrupted != null && mounted) {
      final String status = interrupted['status'] as String? ?? 'Stopped';
      if (status != 'Active Testing') {
        debugPrint('[BugsDayCapture] Interrupted project status is "$status". Bypassing recovery dialog.');
        return;
      }

      final String projectId = interrupted['projectId'] as String;
      final String projectName = interrupted['projectName'] as String;
      final int bugCount = interrupted['bugCount'] as int;

      debugPrint('[BugsDayCapture] Showing Testing Interrupted Dialog for project $projectName');

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          backgroundColor: LadybugColors.cardBackground,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: LadybugColors.cardBorder),
          ),
          title: Text(
            'Testing was interrupted',
            style: LadybugTypography.bodyBold.copyWith(fontSize: 18),
          ),
          content: Text(
            'Your saved bugs in "$projectName" are safe. Would you like to resume testing or start a new session?',
            style: LadybugTypography.caption.copyWith(fontSize: 14),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(context);
                await _dbService.closeAllInterruptedSessions(user.uid);
                await _loadProjects();
              },
              child: const Text('Start New', style: TextStyle(color: LadybugColors.textCaption)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: LadybugColors.btnGradientMid1,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () async {
                Navigator.pop(context);
                await _dbService.closeAllInterruptedSessions(user.uid);
                await _dbService.startSession(projectId);
                await _dbService.updateProjectStatus(projectId, 'Active Testing');

                final started = await NativeOverlayService.startOverlayService(
                  projectName: projectName,
                  badgeCount: bugCount,
                );
                if (started) {
                  await NativeOverlayService.minimizeApp();
                }
              },
              child: const Text('Resume'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _startTesting() async {
    final user = _authService.currentUser;
    if (user == null) return;

    final name = _projectNameController.text.trim();
    if (name.isEmpty) return;

    // Check case-insensitive uniqueness
    final exists = await _dbService.doesProjectNameExist(user.uid, name);
    if (exists) {
      setState(() {
        _nameError = 'A project with this name already exists.';
      });
      return;
    }

    setState(() {
      _isCreatingProject = true;
      _nameError = null;
    });

    try {
      // 1. Check & Request permissions
      final hasOverlay = await NativeOverlayService.checkOverlayPermission();
      if (!hasOverlay) {
        await NativeOverlayService.requestOverlayPermission();
        if (mounted) {
          setState(() {
            _isCreatingProject = false;
          });
        }
        return;
      }

      final grantedMedia = await NativeOverlayService.requestMediaProjection();
      if (!grantedMedia) {
        if (mounted) {
          LadybugSnackBar.show(
            context,
            message: 'Screen capture permission is required.',
            type: SnackBarType.info,
          );
          setState(() {
            _isCreatingProject = false;
          });
        }
        return;
      }

      // 2. Start OverlayService FIRST (waits for [SERVICE_READY])
      final bool started = await NativeOverlayService.startOverlayService(
        projectName: name,
        badgeCount: 0,
      );

      if (!started) {
        debugPrint('[BugsDayCapture] Service start failed or timed out. Aborting session creation.');
        if (mounted) {
          LadybugSnackBar.show(
            context,
            message: 'Could not start testing overlay. Please try again.',
            type: SnackBarType.error,
          );
        }
        return;
      }

      // 3. Service confirmed running! Create project, close old sessions, and start new session row
      await _dbService.closeAllInterruptedSessions(user.uid);
      final newProject = await _dbService.createProject(
        name: name,
        ownerUid: user.uid,
      );
      await _dbService.startSession(newProject.id);
      await _dbService.updateProjectStatus(newProject.id, 'Active Testing');

      // 4. Mark helper box as seen if visible
      if (_showHelperBox) {
        await _markHelperBoxSeen();
      }

      // Clear text field & reload project list
      _projectNameController.clear();
      await _loadProjects();

      // 5. Minimize app to background so user can test
      await NativeOverlayService.minimizeApp();
    } catch (e) {
      if (mounted) {
        LadybugSnackBar.show(
          context,
          message: 'Error creating session: ${e.toString()}',
          type: SnackBarType.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isCreatingProject = false;
        });
      }
    }
  }

  String _getFirstName(String? fullName) {
    if (fullName == null || fullName.trim().isEmpty) return 'Tester';
    return fullName.trim().split(' ').first;
  }

  String _formatRelativeTime(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inSeconds < 60) {
      return 'just now';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return '${difference.inHours}h ago';
    } else if (difference.inDays < 7) {
      return '${difference.inDays}d ago';
    } else {
      return DateFormat('MMM d, yyyy').format(dateTime);
    }
  }

  @override
  Widget build(BuildContext context) {
    final User? user = _authService.currentUser;
    final String firstName = _getFirstName(user?.displayName);
    final String trimmedName = _projectNameController.text.trim();
    final bool isStartEnabled = trimmedName.isNotEmpty && !_isCreatingProject;

    return Scaffold(
      body: LadybugBackground(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: _loadProjects,
            color: LadybugColors.btnGradientMid1,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top Header Bar: User Profile Avatar + Glowing Ring, Name, & Ladybug Icon
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: LadybugColors.btnGradientMid1,
                            width: 2.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: LadybugColors.btnGradientMid1.withValues(alpha: 0.4),
                              blurRadius: 8,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                        child: CircleAvatar(
                          radius: 20,
                          backgroundColor: LadybugColors.cardBackground,
                          backgroundImage: user?.photoURL != null
                              ? NetworkImage(user!.photoURL!)
                              : null,
                          child: user?.photoURL == null
                              ? const Icon(Icons.person, color: Colors.white, size: 20)
                              : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Hello, $firstName!',
                          style: LadybugTypography.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Main App Title with Custom Vector Ladybug Icon
                  Row(
                    children: [
                      Text(
                        AppConfig.appName,
                        style: LadybugTypography.titleLarge.copyWith(fontSize: 28),
                      ),
                      const SizedBox(width: 8),
                      const LadybugIconWidget(size: 28.0, showGlow: false),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Section Title: Create New Project
                  Text(
                    'Create New Project',
                    style: LadybugTypography.sectionHeading,
                  ),
                  const SizedBox(height: 10),

                  // New Testing Session Card
                  LadybugCard(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'New Testing Session',
                          style: LadybugTypography.bodyBold,
                        ),
                        const SizedBox(height: 14),

                        // Label & Input Field
                        Text(
                          'Project Name',
                          style: LadybugTypography.caption,
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _projectNameController,
                          maxLength: 60,
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                          decoration: InputDecoration(
                            hintText: 'e.g., ecommerce_app_testing',
                            counterText: '',
                            errorText: _nameError,
                            suffixIcon: trimmedName.isNotEmpty
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.check_circle, color: LadybugColors.btnGradientMid1, size: 20),
                                      IconButton(
                                        icon: const Icon(Icons.cancel, size: 20, color: LadybugColors.textCaption),
                                        onPressed: () {
                                          _projectNameController.clear();
                                        },
                                      ),
                                    ],
                                  )
                                : null,
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Start Testing Glossy Button
                        LadybugButton(
                          text: 'Start Testing',
                          icon: Icons.play_arrow,
                          isLoading: _isCreatingProject,
                          onPressed: isStartEnabled ? _startTesting : null,
                        ),

                        // Helper Box (shown once)
                        if (_showHelperBox) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1F1A1A),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: LadybugColors.btnGradientMid1.withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.lightbulb_outline, color: LadybugColors.textWarmCream, size: 22),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'App will minimize to a floating button. Tap it anytime to capture screenshots, annotate, and write bug notes.',
                                    style: LadybugTypography.caption.copyWith(fontSize: 12),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: _markHelperBoxSeen,
                                  child: const Icon(Icons.close, size: 18, color: LadybugColors.textCaption),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Section Title: Recent Projects
                  Text(
                    'Recent Projects',
                    style: LadybugTypography.sectionHeading,
                  ),
                  const SizedBox(height: 10),

                  // Projects List
                  if (_isLoading)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24.0),
                        child: CircularProgressIndicator(color: LadybugColors.btnGradientMid1),
                      ),
                    )
                  else if (_projects.isEmpty)
                    LadybugCard(
                      child: Center(
                        child: Column(
                          children: [
                            const Icon(Icons.folder_open, size: 48, color: LadybugColors.textCaption),
                            const SizedBox(height: 10),
                            Text(
                              'No testing sessions yet.',
                              style: LadybugTypography.caption.copyWith(fontSize: 14),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Create a project above to start tracking bugs.',
                              style: LadybugTypography.caption.copyWith(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _projects.length,
                      separatorBuilder: (context, index) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final project = _projects[index];
                        return _buildProjectCard(project);
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProjectCard(ProjectModel project) {
    Color badgeColor;
    Color badgeBg;

    switch (project.status) {
      case 'Active Testing':
        badgeColor = LadybugColors.statusActiveText;
        badgeBg = LadybugColors.statusActiveBg;
        break;
      case 'Saved offline':
        badgeColor = const Color(0xFF66BB6A);
        badgeBg = const Color(0xFF122D16);
        break;
      case 'Stopped':
      default:
        badgeColor = LadybugColors.statusStoppedText;
        badgeBg = LadybugColors.statusStoppedBg;
        break;
    }

    return GestureDetector(
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => ProjectScreen(project: project),
          ),
        );
        await _loadProjects();
      },
      child: LadybugCard(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    project.name,
                    style: LadybugTypography.bodyBold,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${project.bugCount} Bugs Captured • Updated ${_formatRelativeTime(project.updatedAt)}',
                    style: LadybugTypography.caption,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),

            // Status Badge Pill
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: badgeColor.withValues(alpha: 0.5)),
              ),
              child: Text(
                project.status,
                style: TextStyle(
                  color: badgeColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
