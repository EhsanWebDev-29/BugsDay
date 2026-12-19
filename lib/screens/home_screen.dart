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
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        selectedItemColor: const Color(0xFF3D6B35),
        unselectedItemColor: Colors.grey.shade600,
        backgroundColor: Colors.white,
        elevation: 8,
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
          title: const Text('Testing was interrupted'),
          content: Text('Your saved bugs in "$projectName" are safe. Would you like to resume testing or start a new session?'),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(context);
                await _dbService.closeAllInterruptedSessions(user.uid);
                await _loadProjects();
              },
              child: const Text('Start New'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF3D6B35),
                foregroundColor: Colors.white,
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
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Screen capture permission is required.')),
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
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not start testing overlay. Please try again.'),
              backgroundColor: Color(0xFFD32F2F),
            ),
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error creating session: ${e.toString()}')),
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
      backgroundColor: const Color(0xFFFAF7EE),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadProjects,
          color: const Color(0xFF3D6B35),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Bar: Avatar, Greeting & Bell
                Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: const Color(0xFF3D6B35),
                      backgroundImage:
                          user?.photoURL != null ? NetworkImage(user!.photoURL!) : null,
                      child: user?.photoURL == null
                          ? const Icon(Icons.person, color: Colors.white, size: 20)
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Hello, $firstName!',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF2E312D),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.notifications_none, color: Color(0xFF3D6B35)),
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('No new notifications.')),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Main App Title
                const Text(
                  AppConfig.appName,
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF3D6B35),
                  ),
                ),
                const SizedBox(height: 20),

                // Section: Create New Project
                const Text(
                  'Create New Project',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF2E312D),
                  ),
                ),
                const SizedBox(height: 10),

                // Card with Light Green Border
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFA5D6A7), width: 1.5),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black12,
                        blurRadius: 4,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'New Testing Session',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF3D6B35),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Label & Text Field
                      const Text(
                        'Project Name',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF616161),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _projectNameController,
                        maxLength: 60,
                        decoration: InputDecoration(
                          hintText: 'e.g., ecommerce_app_testing',
                          counterText: '',
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          filled: true,
                          fillColor: const Color(0xFFFAF7EE),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(color: Color(0xFFE0E0E0)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(color: Color(0xFF3D6B35), width: 2),
                          ),
                          errorText: _nameError,
                          suffixIcon: trimmedName.isNotEmpty
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.check_circle, color: Color(0xFF3D6B35), size: 20),
                                    IconButton(
                                      icon: const Icon(Icons.cancel, size: 20, color: Colors.grey),
                                      onPressed: () {
                                        _projectNameController.clear();
                                      },
                                    ),
                                  ],
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 16), // Small gap (about 16px)

                      // Start Testing Full Width Button
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: isStartEnabled ? _startTesting : null,
                          icon: _isCreatingProject
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.play_arrow),
                          label: const Text(
                            'Start Testing',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF3D6B35),
                            disabledBackgroundColor: Colors.grey.shade400,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),

                      // Helper Box (shown only once)
                      if (_showHelperBox) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE8F5E9),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFA5D6A7)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.lightbulb_outline, color: Color(0xFF3D6B35), size: 22),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'App will minimize to a floating button. Tap it anytime to capture screenshots, annotate, and write bug notes.',
                                  style: TextStyle(color: Color(0xFF2E312D), fontSize: 12),
                                ),
                              ),
                              GestureDetector(
                                onTap: _markHelperBoxSeen,
                                child: const Icon(Icons.close, size: 18, color: Colors.grey),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Section: Recent Projects
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Recent Projects',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF2E312D),
                      ),
                    ),
                    TextButton(
                      onPressed: () {},
                      child: const Text(
                        'View All',
                        style: TextStyle(
                          color: Color(0xFF3D6B35),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Projects List
                if (_isLoading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24.0),
                      child: CircularProgressIndicator(color: Color(0xFF3D6B35)),
                    ),
                  )
                else if (_projects.isEmpty)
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
                        Icon(Icons.folder_open, size: 48, color: Colors.grey),
                        SizedBox(height: 10),
                        Text(
                          'No testing sessions yet.',
                          style: TextStyle(color: Colors.grey, fontSize: 14),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Create a project above to start tracking bugs.',
                          style: TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      ],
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
    );
  }

  Widget _buildProjectCard(ProjectModel project) {
    Color badgeColor;
    Color badgeBg;

    switch (project.status) {
      case 'Active Testing':
        badgeColor = const Color(0xFF3D6B35);
        badgeBg = const Color(0xFFE8F5E9);
        break;
      case 'Saved offline':
        badgeColor = const Color(0xFF66BB6A);
        badgeBg = const Color(0xFFF1F8E9);
        break;
      case 'Stopped':
      default:
        badgeColor = Colors.grey.shade700;
        badgeBg = Colors.grey.shade200;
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
      child: Card(
        color: Colors.white,
        elevation: 1.5,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE0E0E0), width: 1),
        ),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    project.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF2E312D),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${project.bugCount} Bugs Captured • Updated ${_formatRelativeTime(project.updatedAt)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),

            // Status Badge
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(12),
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
    ),
  );
}
}
