import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Copies a picked camera/gallery photo into app-managed persistent storage
/// so the OS cannot evict it from the temporary cache before sync completes.
class PhotoStorage {
  const PhotoStorage();

  Future<String> persistPhoto(String sourcePath, String visitId) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      return sourcePath;
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final photosDir = Directory(p.join(docsDir.path, 'visit_photos'));
    if (!await photosDir.exists()) {
      await photosDir.create(recursive: true);
    }

    final ext = p.extension(sourcePath).isEmpty
        ? '.jpg'
        : p.extension(sourcePath);
    final destinationPath = p.join(photosDir.path, '$visitId$ext');
    final copied = await source.copy(destinationPath);
    return copied.path;
  }
}
