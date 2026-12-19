import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';

class CloudinaryUploadResult {
  final String secureUrl;
  final String publicId;

  CloudinaryUploadResult({
    required this.secureUrl,
    required this.publicId,
  });
}

class CloudinaryService {
  /// Unsigned image upload to Cloudinary
  static Future<CloudinaryUploadResult?> uploadImage({
    required File imageFile,
    required String uid,
    required String projectId,
  }) async {
    try {
      final cloudName = AppConfig.cloudinaryCloudName;
      final uploadPreset = AppConfig.cloudinaryUploadPreset;
      final folder = 'bugsday/$uid/$projectId';

      final url = Uri.parse('https://api.cloudinary.com/v1_1/$cloudName/image/upload');

      debugPrint('[BugsDayCapture] [UPLOAD_START] ProjectId: $projectId, Uid: $uid');
      debugPrint('[BugsDayCapture] Upload target folder: $folder, Preset: $uploadPreset');

      final request = http.MultipartRequest('POST', url)
        ..fields['upload_preset'] = uploadPreset
        ..fields['folder'] = folder
        ..files.add(await http.MultipartFile.fromPath('file', imageFile.path));

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final secureUrl = data['secure_url'] as String;
        final publicId = data['public_id'] as String;

        debugPrint('[BugsDayCapture] [UPLOAD_SUCCESS] ProjectId: $projectId, PublicID: $publicId, URL: $secureUrl');
        return CloudinaryUploadResult(
          secureUrl: secureUrl,
          publicId: publicId,
        );
      } else {
        debugPrint('[BugsDayCapture] Cloudinary upload FAILED with status ${response.statusCode}: ${response.body}');
        return null;
      }
    } catch (e, stack) {
      debugPrint('[BugsDayCapture] Exception in Cloudinary upload: $e');
      debugPrint(stack.toString());
      return null;
    }
  }
}
