import 'package:supabase_flutter/supabase_flutter.dart';

import 'api_service.dart';
import 'photo_upload_service.dart';

class SeedlingRequestPhoto {
  final int id;
  final String url;
  final String name;

  const SeedlingRequestPhoto({
    required this.id,
    required this.url,
    required this.name,
  });
}

/// Photos attached to a Seedling Request. They live in the shared `photo`
/// table: project_type_id is Seedling Request, and activity_id is the
/// transaction_id shared by the request's seedling_transaction rows.
class SeedlingRequestPhotoService {
  const SeedlingRequestPhotoService._();

  static const int _projectTypeId = 7;
  static const String _folder = 'public/seedling_request';

  static Future<List<SeedlingRequestPhoto>> load(int requestId) async {
    final rows = await ApiService.getPhotosForActivity(
      projectTypeId: _projectTypeId,
      activityId: requestId,
    );

    return rows
        .map((row) => SeedlingRequestPhoto(
              id: (row['id'] as num).toInt(),
              url: (row['photo_url'] ?? '').toString(),
              name: (row['name'] ?? 'photo.jpg').toString(),
            ))
        .toList();
  }

  /// Uploads the picked image at [localPath] and links it to the request.
  /// Pass [deleteLocalFile] as false for gallery picks, where the path can
  /// be the user's original file.
  static Future<void> add({
    required int requestId,
    required String localPath,
    required int index,
    required bool deleteLocalFile,
  }) async {
    final lower = localPath.toLowerCase();
    final extension = lower.endsWith('.png')
        ? 'png'
        : lower.endsWith('.webp')
            ? 'webp'
            : 'jpg';
    final fileName = 'seedling_request_${requestId}_'
        '${DateTime.now().millisecondsSinceEpoch}_${index + 1}.$extension';

    final photoUrl = await PhotoUploadService.upload(
      bucket: ApiService.activityPhotoStorageBucket,
      objectPath: '$_folder/$fileName',
      localPath: localPath,
      contentType: extension == 'jpg' ? 'image/jpeg' : 'image/$extension',
      deleteLocalFile: deleteLocalFile,
    );

    await ApiService.createPhotoRow(
      projectTypeId: _projectTypeId,
      activityId: requestId,
      photoUrl: photoUrl,
      name: fileName,
    );
  }

  /// Soft delete, like the other activity photos.
  static Future<void> remove(List<int> photoIds) async {
    if (photoIds.isEmpty) return;
    final updated = await Supabase.instance.client
        .from('photo')
        .update({'is_deleted': 1})
        .inFilter('id', photoIds)
        .select('id');
    // Row level security skips rows silently rather than raising.
    if (updated.length != photoIds.length) {
      throw Exception('Some photos could not be removed.');
    }
  }

  static Future<void> removeForRequest(int requestId) async {
    await Supabase.instance.client
        .from('photo')
        .update({'is_deleted': 1})
        .eq('project_type_id', _projectTypeId)
        .eq('activity_id', requestId);
  }
}
