// ================================================================
// image_compressor_stub.dart — Android/iOS (native) implementation
// ================================================================
// Swapped in for image_compressor_web.dart on native builds via the
// `if (dart.library.html)` conditional import in
// cloudinary_upload_service.dart — same convention as
// crop_source_provider_stub.dart / crop_source_provider_web.dart.
// On native, FlutterImageCompress leverages native C/Android/iOS codecs
// with WebP format (CompressFormat.webp) for 60-80% smaller file sizes
// while maintaining sharp document readability on KYC/photos.
import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';

const List<int> _qualitySteps = [88, 82, 75, 68, 60];
const List<int> _dimensionSteps = [1920, 1600, 1280, 1080];

Future<Uint8List> compressImage(
  Uint8List bytes, {
  required int targetBytes,
}) async {
  Uint8List? best;

  for (final dimension in _dimensionSteps) {
    final floorQuality = _qualitySteps.last;
    
    final floorWebp = await FlutterImageCompress.compressWithList(
      bytes,
      minWidth: dimension,
      minHeight: dimension,
      quality: floorQuality,
      format: CompressFormat.webp,
    );

    if (best == null || floorWebp.length < best.length) best = floorWebp;
    if (floorWebp.length > targetBytes) continue;

    for (final quality in _qualitySteps) {
      if (quality == floorQuality) return floorWebp;
      final webp = await FlutterImageCompress.compressWithList(
        bytes,
        minWidth: dimension,
        minHeight: dimension,
        quality: quality,
        format: CompressFormat.webp,
      );
      if (webp.length <= targetBytes) return webp;
    }
    return floorWebp;
  }

  if (best == null || best.isEmpty) {
    throw Exception(
      'Could not read this image (unsupported or corrupt format). '
      'Please try a different photo (JPEG works best).',
    );
  }

  return best;
}
