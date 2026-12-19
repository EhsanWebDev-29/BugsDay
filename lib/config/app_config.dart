/// Application Configuration
class AppConfig {
  static const String appName = 'BugsDay';
  static const String packageName = 'com.bugsday.app';

  // Cloudinary owner values (unsigned upload preset)
  static const String cloudinaryCloudName = 'ideqspgt';
  static const String cloudinaryUploadPreset = 'bugsday_unsigned';

  // Policy & Terms URLs
  // TODO: Replace with real production Terms of Service and Privacy Policy URLs provided by app owner
  static const String termsOfServiceUrl = 'https://bugsday.app/terms';
  static const String privacyPolicyUrl = 'https://bugsday.app/privacy';

  // Limits
  static const int bugLimitPerProject = 100;
  static const int warningBugLimit = 80;
  static const int maxDescriptionWords = 1000;
}
