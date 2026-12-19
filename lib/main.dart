import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'config/app_config.dart';
import 'screens/login_screen.dart';
import 'services/auth_service.dart';
import 'services/overlay_service.dart';

import 'screens/home_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  NativeOverlayService.initialize();
  runApp(const BugsDayApp());
}

class BugsDayApp extends StatelessWidget {
  const BugsDayApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3D6B35), // Primary dark green
          primary: const Color(0xFF3D6B35),
        ),
        scaffoldBackgroundColor: const Color(0xFFFAF7EE),
        useMaterial3: true,
      ),
      home: const AuthGate(),
    );
  }
}

/// Listens to auth state changes and toggles between LoginScreen & Home
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: AuthService().authStateChanges,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(
              child: CircularProgressIndicator(
                color: Color(0xFF3D6B35),
              ),
            ),
          );
        }
        if (snapshot.hasData && snapshot.data != null) {
          return const HomeScreenWrapper();
        }
        return const LoginScreen();
      },
    );
  }
}

class SpikeHomePage extends StatefulWidget {
  const SpikeHomePage({super.key});

  @override
  State<SpikeHomePage> createState() => _SpikeHomePageState();
}

class _SpikeHomePageState extends State<SpikeHomePage> {
  final AuthService _authService = AuthService();
  bool _hasOverlayPermission = false;
  bool _isProjectionGranted = false;
  bool _isServiceRunning = false;
  String? _lastCapturedImagePath;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();

    NativeOverlayService.onScreenCapturedCallback = (imagePath) {
      setState(() {
        _lastCapturedImagePath = imagePath;
        _statusMessage =
            'Screenshot successfully captured and saved!\nPath: $imagePath';
      });
    };

    NativeOverlayService.onTakePhotoCallback = () {
      setState(() {
        _statusMessage = 'Take Photo action received from floating menu!';
      });
    };

    NativeOverlayService.onStopTestingCallback = () {
      setState(() {
        _isServiceRunning = false;
        _statusMessage = 'Testing stopped from floating menu.';
      });
    };

    NativeOverlayService.onCaptureErrorCallback = (error) {
      setState(() {
        _statusMessage = 'Capture error: $error';
      });
    };

    _checkPermission();
  }

  Future<void> _checkPermission() async {
    final hasPerm = await NativeOverlayService.checkOverlayPermission();
    setState(() {
      _hasOverlayPermission = hasPerm;
    });
  }

  Future<void> _requestOverlayPermission() async {
    await NativeOverlayService.requestOverlayPermission();
    await Future.delayed(const Duration(seconds: 1));
    await _checkPermission();
  }

  Future<void> _startSpikeSession() async {
    if (!_hasOverlayPermission) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Display over other apps permission is required for overlay.'),
        ),
      );
      await _requestOverlayPermission();
      return;
    }

    if (!_isProjectionGranted) {
      final granted = await NativeOverlayService.requestMediaProjection();
      if (!granted) {
        setState(() {
          _statusMessage =
              'Screen capture permission is required to capture screenshots.';
        });
        return;
      }
      setState(() {
        _isProjectionGranted = true;
      });
    }

    final started = await NativeOverlayService.startOverlayService(
      projectName: 'Spike Test Project',
      badgeCount: 0,
    );

    if (started) {
      setState(() {
        _isServiceRunning = true;
        _statusMessage =
            'Overlay service started! Minimizing app to background...';
      });
      await NativeOverlayService.minimizeApp();
    } else {
      setState(() {
        _statusMessage = 'Failed to start overlay service.';
      });
    }
  }

  Future<void> _stopSpikeSession() async {
    await NativeOverlayService.stopOverlayService();
    setState(() {
      _isServiceRunning = false;
      _statusMessage = 'Overlay service stopped.';
    });
  }

  Future<void> _handleSignOut() async {
    await _authService.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final User? user = _authService.currentUser;
    final String displayName = user?.displayName ?? 'Tester';

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Hello, $displayName!',
          style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 18),
        ),
        backgroundColor: const Color(0xFF3D6B35),
        actions: [
          IconButton(
            tooltip: 'Sign Out',
            icon: const Icon(Icons.logout, color: Colors.white),
            onPressed: _handleSignOut,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // User Auth Info Card
            Card(
              color: Colors.white,
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFF3D6B35), width: 1.5),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: const Color(0xFF3D6B35),
                      backgroundImage:
                          user?.photoURL != null ? NetworkImage(user!.photoURL!) : null,
                      child: user?.photoURL == null
                          ? const Icon(Icons.person, color: Colors.white)
                          : null,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user?.displayName ?? 'Signed in User',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF3D6B35),
                            ),
                          ),
                          Text(
                            user?.email ?? 'Google Account',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.green),
                      ),
                      child: const Text(
                        'Firebase Auth',
                        style: TextStyle(
                          color: Colors.green,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Status Card
            Card(
              color: Colors.white,
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.grey.shade300, width: 1),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Testing Status',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF3D6B35),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildStatusRow(
                      'Overlay Permission:',
                      _hasOverlayPermission ? 'Granted' : 'Not Granted',
                      _hasOverlayPermission ? Colors.green : Colors.red,
                    ),
                    const SizedBox(height: 8),
                    _buildStatusRow(
                      'MediaProjection Permission:',
                      _isProjectionGranted ? 'Granted' : 'Not Granted',
                      _isProjectionGranted ? Colors.green : Colors.orange,
                    ),
                    const SizedBox(height: 8),
                    _buildStatusRow(
                      'Overlay Service:',
                      _isServiceRunning ? 'Active' : 'Inactive',
                      _isServiceRunning ? Colors.green : Colors.grey,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Permission Button
            if (!_hasOverlayPermission)
              ElevatedButton.icon(
                onPressed: _requestOverlayPermission,
                icon: const Icon(Icons.display_settings),
                label: const Text('Grant Display Over Other Apps Permission'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            if (!_hasOverlayPermission) const SizedBox(height: 12),

            // Start Spike Session Button
            ElevatedButton.icon(
              onPressed: _isServiceRunning ? _stopSpikeSession : _startSpikeSession,
              icon: Icon(_isServiceRunning ? Icons.stop : Icons.play_arrow),
              label: Text(
                _isServiceRunning ? 'Stop Testing' : 'Start Testing',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    _isServiceRunning ? const Color(0xFFD32F2F) : const Color(0xFF3D6B35),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Helper Info Box
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFA5D6A7)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.lightbulb_outline, color: Color(0xFF3D6B35)),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'App will minimize to a floating button. Tap it anytime to capture screenshots, annotate, and write bug notes.',
                      style: TextStyle(color: Color(0xFF2E312D), fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Status message
            if (_statusMessage != null)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Text(
                  _statusMessage!,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
              ),
            const SizedBox(height: 16),

            // Captured Screenshot display area
            if (_lastCapturedImagePath != null) ...[
              const Text(
                'Captured Screenshot:',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF3D6B35),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFF3D6B35), width: 2),
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.file(
                  File(_lastCapturedImagePath!),
                  height: 350,
                  fit: BoxFit.contain,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatusRow(String label, String value, Color color) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: color, width: 1),
          ),
          child: Text(
            value,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}
