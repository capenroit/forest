import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../service/api_service.dart';
import '../service/seedling_request_photo_service.dart';

/// A photo chosen in this session and not yet uploaded.
class PickedRequestPhoto {
  final String path;
  final Uint8List bytes;
  final bool fromCamera;

  const PickedRequestPhoto({
    required this.path,
    required this.bytes,
    required this.fromCamera,
  });
}

/// Thumbnails of a request's saved and newly picked photos, plus the
/// camera / gallery buttons. The form owns the lists.
class SeedlingRequestPhotoSection extends StatefulWidget {
  const SeedlingRequestPhotoSection({
    super.key,
    required this.existingPhotos,
    required this.pickedPhotos,
    required this.onPicked,
    required this.onRemoveExisting,
    required this.onRemovePicked,
  });

  final List<SeedlingRequestPhoto> existingPhotos;
  final List<PickedRequestPhoto> pickedPhotos;
  final ValueChanged<PickedRequestPhoto> onPicked;
  final ValueChanged<SeedlingRequestPhoto> onRemoveExisting;
  final ValueChanged<PickedRequestPhoto> onRemovePicked;

  @override
  State<SeedlingRequestPhotoSection> createState() =>
      _SeedlingRequestPhotoSectionState();
}

class _SeedlingRequestPhotoSectionState
    extends State<SeedlingRequestPhotoSection> {
  final ImagePicker _imagePicker = ImagePicker();
  final Map<int, Future<Uint8List>> _existingBytes = {};
  bool _isPicking = false;

  Future<void> _pick(ImageSource source) async {
    if (_isPicking) return;
    setState(() => _isPicking = true);

    try {
      // Downscaled so uploads stay small on mobile data.
      final photo = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (photo == null) return;

      final bytes = await photo.readAsBytes();
      if (!mounted) return;
      widget.onPicked(PickedRequestPhoto(
        path: photo.path,
        bytes: bytes,
        fromCamera: source == ImageSource.camera,
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to add photo: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isPicking = false);
    }
  }

  Widget _thumbnail({required Widget image, required VoidCallback onRemove}) {
    return SizedBox(
      width: 84,
      height: 84,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(8), child: image),
          Positioned(
            top: 2,
            right: 2,
            child: InkWell(
              onTap: onRemove,
              child: const CircleAvatar(
                radius: 11,
                backgroundColor: Colors.black54,
                child: Icon(Icons.close, color: Colors.white, size: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _existingImage(SeedlingRequestPhoto photo) {
    return FutureBuilder<Uint8List>(
      future: _existingBytes.putIfAbsent(
        photo.id,
        () => ApiService.downloadActivityPhoto(photo.url),
      ),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return Image.memory(snapshot.data!, fit: BoxFit.cover);
        }
        return Container(
          color: const Color(0xFFEFEFF2),
          child: Center(
            child: snapshot.hasError
                ? const Icon(Icons.broken_image_outlined, color: Colors.grey)
                : const CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      },
    );
  }

  Widget _pickButton(IconData icon, String label, ImageSource source) {
    return Expanded(
      child: OutlinedButton.icon(
        onPressed: _isPicking ? null : () => _pick(source),
        icon: Icon(icon),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          side: const BorderSide(color: Color(0xFF1B8B5E)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasPhotos =
        widget.existingPhotos.isNotEmpty || widget.pickedPhotos.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasPhotos) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final photo in widget.existingPhotos)
                _thumbnail(
                  image: _existingImage(photo),
                  onRemove: () => widget.onRemoveExisting(photo),
                ),
              for (final photo in widget.pickedPhotos)
                _thumbnail(
                  image: Image.memory(photo.bytes, fit: BoxFit.cover),
                  onRemove: () => widget.onRemovePicked(photo),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            _pickButton(
                Icons.photo_camera_outlined, 'Camera', ImageSource.camera),
            const SizedBox(width: 10),
            _pickButton(
                Icons.photo_library_outlined, 'Gallery', ImageSource.gallery),
          ],
        ),
      ],
    );
  }
}
