import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/app_config.dart';
import '../services/auth_service.dart';
import '../theme/ladybug_background.dart';
import '../theme/ladybug_card.dart';
import '../theme/ladybug_colors.dart';
import '../theme/ladybug_icon.dart';
import '../theme/ladybug_snackbar.dart';
import '../theme/ladybug_typography.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final AuthService _authService = AuthService();
  bool _isLoading = false;

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final credential = await _authService.signInWithGoogle();
      if (credential == null && mounted) {
        LadybugSnackBar.show(
          context,
          message: 'Sign-in canceled by user.',
          type: SnackBarType.info,
        );
      }
    } catch (e) {
      if (mounted) {
        LadybugSnackBar.show(
          context,
          message: 'Sign-in failed: ${e.toString()}',
          type: SnackBarType.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _openPolicyUrl(String url) async {
    if (url.contains('bugsday.app') || url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Coming soon')),
      );
      return;
    }
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Coming soon')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LadybugBackground(
        child: SafeArea(
          child: Column(
            children: [
              // Top Header Area with Vector Ladybug Logo, Title & Subtitle
              Expanded(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SizedBox(height: 12),
                        // Ladybug Vector Icon Logo
                        const LadybugIconWidget(size: 80.0, showGlow: true),
                        const SizedBox(height: 16),
                        // Title
                        Text(
                          AppConfig.appName,
                          style: LadybugTypography.titleLarge.copyWith(fontSize: 32),
                        ),
                        const SizedBox(height: 6),
                        // Subtitle
                        Text(
                          'Instant Screen Capture & Bug Reporting',
                          textAlign: TextAlign.center,
                          style: LadybugTypography.caption.copyWith(fontSize: 14),
                        ),
                        const SizedBox(height: 72),
                        // Center Phone & Ladybug Target Graphic
                        const PhoneBugTargetGraphic(),
                      ],
                    ),
                  ),
                ),
              ),

              // Bottom Frosted Dark Glass Card
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: LadybugCard(
                  borderRadius: 24.0,
                  showRedTopBorder: true,
                  padding: const EdgeInsets.symmetric(horizontal: 15,vertical: 30),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Welcome',
                        style: LadybugTypography.titleLarge.copyWith(fontSize: 24),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Sign in to start tracking bugs',
                        style: LadybugTypography.caption.copyWith(fontSize: 14),
                      ),
                      const SizedBox(height: 20),

                      // Sign in with Google Button
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          onPressed: _isLoading ? null : _handleGoogleSignIn,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFFFF8EA), // Cream white
                            foregroundColor: const Color(0xFF1F1F23),
                            elevation: 4,
                            shadowColor: Colors.black45,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.8),
                                width: 1.0,
                              ),
                            ),
                          ),
                          child: _isLoading
                              ? const SizedBox(
                                  height: 22,
                                  width: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: LadybugColors.btnGradientMid1,
                                  ),
                                )
                              : Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    // Official Google "G" Icon
                                    Image.network(
                                      'https://upload.wikimedia.org/wikipedia/commons/5/53/Google_%22G%22_Logo.svg',
                                      height: 22,
                                      width: 22,
                                      errorBuilder: (context, error, stackTrace) =>
                                          const Icon(Icons.g_mobiledata, size: 28, color: Color(0xFF4285F4)),
                                    ),
                                    const SizedBox(width: 12),
                                    const Text(
                                      'Sign in with Google',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF1F1F23),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),

                      const SizedBox(height: 18),

                      // Terms & Privacy Links
                      Center(
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'By signing in, you agree to our ',
                              style: LadybugTypography.caption.copyWith(fontSize: 12),
                            ),
                            GestureDetector(
                              onTap: () => _openPolicyUrl(AppConfig.termsOfServiceUrl),
                              child: Text(
                                'Terms of Service',
                                style: LadybugTypography.caption.copyWith(
                                  fontSize: 12,
                                  color: LadybugColors.textError,
                                  fontWeight: FontWeight.bold,
                                  decoration: TextDecoration.underline,
                                  decorationColor: LadybugColors.textError,
                                ),
                              ),
                            ),
                            Text(
                              ' & ',
                              style: LadybugTypography.caption.copyWith(fontSize: 12),
                            ),
                            GestureDetector(
                              onTap: () => _openPolicyUrl(AppConfig.privacyPolicyUrl),
                              child: Text(
                                'Privacy Policy',
                                style: LadybugTypography.caption.copyWith(
                                  fontSize: 12,
                                  color: LadybugColors.textError,
                                  fontWeight: FontWeight.bold,
                                  decoration: TextDecoration.underline,
                                  decorationColor: LadybugColors.textError,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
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

/// Phone & Bug Target Marker Graphic Widget
class PhoneBugTargetGraphic extends StatelessWidget {
  const PhoneBugTargetGraphic({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 200,
      height: 200,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Outer Concentric Red Target Radar Circles
          Container(
            width: 190,
            height: 190,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: LadybugColors.btnGradientMid1.withValues(alpha: 0.15),
                width: 1.5,
              ),
            ),
          ),
          Container(
            width: 155,
            height: 155,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: LadybugColors.btnGradientMid1.withValues(alpha: 0.3),
                width: 1.5,
              ),
            ),
          ),
          // Dark Phone Frame
          Container(
            width: 110,
            height: 160,
            decoration: BoxDecoration(
              color: const Color(0xFF121216),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: LadybugColors.btnGradientMid1.withValues(alpha: 0.8),
                width: 2.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: LadybugColors.btnGradientMid1.withValues(alpha: 0.3),
                  blurRadius: 16,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Column(
              children: [
                const SizedBox(height: 8),
                // Camera notch
                Container(
                  width: 28,
                  height: 4,
                  decoration: BoxDecoration(
                    color: LadybugColors.btnGradientMid1.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const Expanded(
                  child: Center(
                    child: LadybugIconWidget(size: 42.0, showGlow: false),
                  ),
                ),
                // Home bar
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  width: 32,
                  height: 3,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade600,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          ),
          // Target Pin Marker Badge
          Positioned(
            right: 22,
            top: 24,
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: LadybugColors.btnGradientMid1,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: LadybugColors.btnGradientMid1.withValues(alpha: 0.6),
                    blurRadius: 8,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: const Icon(Icons.gps_fixed, size: 20, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
