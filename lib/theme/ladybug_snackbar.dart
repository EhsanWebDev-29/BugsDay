import 'package:flutter/material.dart';
import 'ladybug_colors.dart';
import 'ladybug_typography.dart';

/// Type of Ladybug SnackBar
enum SnackBarType { success, error, info }

/// Reusable Glossy 3D Ladybug SnackBar Helper
class LadybugSnackBar {
  /// Shows a glossy 3D Ladybug SnackBar on the provided ScaffoldMessenger
  static void show(
    BuildContext context, {
    required String message,
    SnackBarType type = SnackBarType.success,
    Duration duration = const Duration(seconds: 3),
    SnackBarAction? action,
  }) {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      build(
        message: message,
        type: type,
        duration: duration,
        action: action,
      ),
    );
  }

  /// Builds a glossy 3D SnackBar widget
  static SnackBar build({
    required String message,
    SnackBarType type = SnackBarType.success,
    Duration duration = const Duration(seconds: 3),
    SnackBarAction? action,
  }) {
    List<Color> gradientColors;
    Color glowColor;
    Color iconColor;
    Color borderColor;
    IconData icon;

    switch (type) {
      case SnackBarType.error:
        gradientColors = const [
          Color(0xFFFF5247),
          Color(0xFFD32F2F),
          Color(0xFFB71C1C),
          Color(0xFF8B0000),
        ];
        glowColor = const Color(0xFFFF5247);
        iconColor = Colors.white;
        borderColor = Colors.white.withValues(alpha: 0.35);
        icon = Icons.error_outline;
        break;
      case SnackBarType.info:
        gradientColors = const [
          Color(0xFF381518), // Dark glossy red top highlight
          Color(0xFF2B1013), // Dark card glass burgundy
          Color(0xFF1F0C0F), // Dark glass mid
          Color(0xFF180A0C), // Deep jet black base
        ];
        glowColor = const Color(0xFFE5392B);
        iconColor = const Color(0xFFFF5247); // Red info icon
        borderColor = const Color(0xFFE5392B).withValues(alpha: 0.5);
        icon = Icons.info_outline;
        break;
      case SnackBarType.success:
        gradientColors = const [
          LadybugColors.btnGradientTop,
          LadybugColors.btnGradientMid1,
          LadybugColors.btnGradientMid2,
          LadybugColors.btnGradientBottom,
        ];
        glowColor = LadybugColors.btnGlow;
        iconColor = Colors.white;
        borderColor = Colors.white.withValues(alpha: 0.35);
        icon = Icons.check_circle_outline;
        break;
    }

    return SnackBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      padding: EdgeInsets.zero,
      duration: duration,
      content: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: glowColor.withValues(alpha: 0.45),
              blurRadius: 12,
              spreadRadius: 1,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: gradientColors,
                stops: const [0.0, 0.35, 0.7, 1.0],
              ),
              border: Border.all(
                color: borderColor,
                width: 1.0,
              ),
            ),
            child: Stack(
              children: [
                // Top Gloss Reflection Line
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 20,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withValues(alpha: 0.25),
                          Colors.white.withValues(alpha: 0.03),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Icon(icon, color: iconColor, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          message,
                          style: LadybugTypography.bodyRegular.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (action != null) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: action.onPressed,
                          style: TextButton.styleFrom(
                            backgroundColor: Colors.white.withValues(alpha: 0.25),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                              side: BorderSide(color: Colors.white.withValues(alpha: 0.5)),
                            ),
                          ),
                          child: Text(
                            action.label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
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
