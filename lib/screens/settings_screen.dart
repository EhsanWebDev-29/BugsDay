import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/app_config.dart';
import '../services/auth_service.dart';
import '../theme/ladybug_background.dart';
import '../theme/ladybug_card.dart';
import '../theme/ladybug_colors.dart';
import '../theme/ladybug_snackbar.dart';
import '../theme/ladybug_typography.dart';

/// Settings screen for Account management and About information in Ladybug Dark Theme
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final AuthService _authService = AuthService();
  String _appVersion = '1.0.0';

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    try {
      final PackageInfo info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _appVersion = info.version;
      });
    } catch (_) {}
  }

  Future<void> _handleSignOut() async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: LadybugColors.cardBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: LadybugColors.cardBorder),
        ),
        title: Text(
          'Sign out?',
          style: LadybugTypography.bodyBold.copyWith(fontSize: 18),
        ),
        content: Text(
          'Are you sure you want to sign out of BugsDay?',
          style: LadybugTypography.caption.copyWith(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel', style: TextStyle(color: LadybugColors.textCaption)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: LadybugColors.btnGradientMid1,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      debugPrint('[BugsDayCapture] User confirmed sign out.');
      await _authService.signOut();
    }
  }

  Future<void> _openUrl(String url) async {
    if (url.contains('bugsday.app') || url.isEmpty) {
      LadybugSnackBar.show(
        context,
        message: 'Coming soon',
        type: SnackBarType.info,
      );
      return;
    }
    final Uri uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      LadybugSnackBar.show(
        context,
        message: 'Coming soon',
        type: SnackBarType.info,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final User? user = _authService.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Settings',
          style: LadybugTypography.titleMedium,
        ),
        backgroundColor: LadybugColors.bgGradientStart,
        elevation: 0,
      ),
      body: LadybugBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Section Account
                Text(
                  'Account',
                  style: LadybugTypography.sectionHeading,
                ),
                const SizedBox(height: 10),
                LadybugCard(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    children: [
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
                              radius: 24,
                              backgroundColor: LadybugColors.cardBackground,
                              backgroundImage: user?.photoURL != null
                                  ? NetworkImage(user!.photoURL!)
                                  : null,
                              child: user?.photoURL == null
                                  ? const Icon(Icons.person, color: Colors.white, size: 24)
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user?.displayName ?? 'User Name',
                                  style: LadybugTypography.bodyBold,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  user?.email ?? '',
                                  style: LadybugTypography.caption,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _handleSignOut,
                          icon: const Icon(Icons.logout, color: LadybugColors.textError, size: 18),
                          label: Text(
                            'Sign out',
                            style: LadybugTypography.bodyBold.copyWith(
                              color: LadybugColors.textError,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: LadybugColors.textError, width: 1.2),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Section About
                Text(
                  'About',
                  style: LadybugTypography.sectionHeading,
                ),
                const SizedBox(height: 10),
                LadybugCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.info_outline, color: LadybugColors.textError),
                        title: Text('App Version', style: LadybugTypography.bodyRegular),
                        trailing: Text(
                          'Version $_appVersion',
                          style: LadybugTypography.caption.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      const Divider(height: 1, color: LadybugColors.cardBorder),
                      ListTile(
                        leading: const Icon(Icons.description_outlined, color: LadybugColors.textError),
                        title: Text('Terms of Service', style: LadybugTypography.bodyRegular),
                        trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: LadybugColors.textCaption),
                        onTap: () => _openUrl(AppConfig.termsOfServiceUrl),
                      ),
                      const Divider(height: 1, color: LadybugColors.cardBorder),
                      ListTile(
                        leading: const Icon(Icons.privacy_tip_outlined, color: LadybugColors.textError),
                        title: Text('Privacy Policy', style: LadybugTypography.bodyRegular),
                        trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: LadybugColors.textCaption),
                        onTap: () => _openUrl(AppConfig.privacyPolicyUrl),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
