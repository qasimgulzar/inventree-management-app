import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';

/// Compresses an image file to WebP: ~1280 px, quality 80, EXIF stripped.
Future<Uint8List?> compressToWebp(String path) {
  return FlutterImageCompress.compressWithFile(
    path,
    minWidth: 1280,
    minHeight: 1280,
    quality: 80,
    format: CompressFormat.webp,
    autoCorrectionAngle: true,
    keepExif: false,
  );
}
