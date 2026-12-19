import 'package:flutter/services.dart';

class NativeOverlayService {
  static const MethodChannel _channel =
      MethodChannel('com.bugsday.app/overlay_capture');

  static Function(String imagePath)? onScreenCapturedCallback;
  static Function()? onTakePhotoCallback;
  static Function()? onStopTestingCallback;
  static Function(String error)? onCaptureErrorCallback;

  static bool _initialized = false;

  static void initialize() {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onScreenCaptured':
          final args = call.arguments as Map?;
          final imagePath = args?['imagePath'] as String?;
          if (imagePath != null && onScreenCapturedCallback != null) {
            onScreenCapturedCallback!(imagePath);
          }
          break;
        case 'onTakePhotoRequested':
          if (onTakePhotoCallback != null) {
            onTakePhotoCallback!();
          }
          break;
        case 'onStopTestingRequested':
          if (onStopTestingCallback != null) {
            onStopTestingCallback!();
          }
          break;
        case 'onCaptureError':
          final args = call.arguments as Map?;
          final error = args?['error'] as String? ?? 'Screen capture error';
          if (onCaptureErrorCallback != null) {
            onCaptureErrorCallback!(error);
          }
          break;
      }
    });
  }

  static Future<bool> checkOverlayPermission() async {
    try {
      final bool hasPermission =
          await _channel.invokeMethod('checkOverlayPermission');
      return hasPermission;
    } catch (e) {
      return false;
    }
  }

  static Future<void> requestOverlayPermission() async {
    try {
      await _channel.invokeMethod('requestOverlayPermission');
    } catch (_) {}
  }

  static Future<bool> requestMediaProjection() async {
    try {
      final bool granted =
          await _channel.invokeMethod('requestMediaProjection');
      return granted;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> startOverlayService({
    required String projectName,
    int badgeCount = 0,
  }) async {
    try {
      final bool started = await _channel.invokeMethod(
        'startOverlayService',
        {
          'projectName': projectName,
          'badgeCount': badgeCount,
        },
      );
      return started;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> stopOverlayService() async {
    try {
      final bool stopped = await _channel.invokeMethod('stopOverlayService');
      return stopped;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> updateBadgeCount(int count) async {
    try {
      final bool updated = await _channel.invokeMethod(
        'updateBadgeCount',
        {'badgeCount': count},
      );
      return updated;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> minimizeApp() async {
    try {
      final bool minimized = await _channel.invokeMethod('minimizeApp');
      return minimized;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> isOverlayServiceRunning() async {
    try {
      final bool isRunning = await _channel.invokeMethod('isOverlayServiceRunning');
      return isRunning;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> openPdfFile(String filePath) async {
    try {
      final bool success = await _channel.invokeMethod('openPdfFile', {
        'filePath': filePath,
      });
      return success;
    } catch (e) {
      return false;
    }
  }
}
