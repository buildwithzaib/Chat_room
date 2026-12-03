import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class MediaUploadService {
  MediaUploadService._();

  static final MediaUploadService instance = MediaUploadService._();

  static const _cloudName = 'gogydhsb';
  static const _uploadPreset = 'chat_app_profile';

  // Keep image, video, and voice uploads on the same Cloudinary request path.
  Future<String?> uploadImage(File imageFile) {
    return _upload(imageFile, resourceType: 'image', mediaName: 'IMAGE');
  }

  Future<String?> uploadVideo(File videoFile) {
    return _upload(videoFile, resourceType: 'video', mediaName: 'VIDEO');
  }

  Future<String?> uploadVoice(File audioFile) {
    return _upload(audioFile, resourceType: 'video', mediaName: 'VOICE');
  }

  Future<String?> _upload(
    File file, {
    required String resourceType,
    required String mediaName,
  }) async {
    try {
      final url = Uri.parse(
        'https://api.cloudinary.com/v1_1/$_cloudName/$resourceType/upload',
      );
      final request = http.MultipartRequest('POST', url)
        ..fields['upload_preset'] = _uploadPreset
        ..files.add(await http.MultipartFile.fromPath('file', file.path));

      final response = await request.send();
      final responseData = await response.stream.bytesToString();

      if (response.statusCode != 200) {
        debugPrint('CLOUDINARY $mediaName ERROR: $responseData');
        return null;
      }

      final decodedData = jsonDecode(responseData) as Map<String, dynamic>;
      final mediaUrl = decodedData['secure_url'] as String?;
      if (mediaUrl == null || mediaUrl.isEmpty) {
        debugPrint('CLOUDINARY $mediaName ERROR: secure_url missing');
        return null;
      }

      debugPrint('$mediaName UPLOADED: $mediaUrl');
      return mediaUrl;
    } catch (error) {
      debugPrint('$mediaName UPLOAD ERROR: $error');
      return null;
    }
  }
}
